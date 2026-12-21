use anyhow::{Result, anyhow, ensure};
use cpal::{
    FromSample, Sample, SampleFormat, SizedSample,
    traits::{DeviceTrait, HostTrait, StreamTrait},
};
use std::{
    fs::File,
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicU32, Ordering::Relaxed},
        mpsc,
    },
};
use symphonia::core::{
    audio::SampleBuffer, codecs::DecoderOptions, formats::FormatOptions, io::MediaSourceStream,
    meta::MetadataOptions, probe::Hint,
};

type Writer = hound::WavWriter<std::io::BufWriter<File>>;
fn writer(path: &Path, rate: u32) -> Result<Writer> {
    Ok(Writer::create(
        path,
        hound::WavSpec {
            channels: 1,
            sample_rate: rate,
            bits_per_sample: 16,
            sample_format: hound::SampleFormat::Int,
        },
    )?)
}
pub fn convert(source: &Path, out: &Path) -> Result<f64> {
    let mut hint = Hint::new();
    if let Some(ext) = source.extension().and_then(|x| x.to_str()) {
        hint.with_extension(ext);
    }
    let media = MediaSourceStream::new(Box::new(File::open(source)?), Default::default());
    let mut fmt = symphonia::default::get_probe()
        .format(
            &hint,
            media,
            &FormatOptions::default(),
            &MetadataOptions::default(),
        )?
        .format;
    let t = fmt.default_track().ok_or(anyhow!("未找到音轨"))?;
    let id = t.id;
    let mut dec =
        symphonia::default::get_codecs().make(&t.codec_params, &DecoderOptions::default())?;
    let mut w = writer(out, 16000)?;
    let (mut phase, mut sum) = (0u32, 0f32);
    loop {
        let p = match fmt.next_packet() {
            Ok(p) => p,
            Err(symphonia::core::errors::Error::IoError(e))
                if e.kind() == std::io::ErrorKind::UnexpectedEof =>
            {
                break;
            }
            Err(e) => return Err(e.into()),
        };
        if p.track_id() != id {
            continue;
        }
        let buf = dec.decode(&p)?;
        let spec = *buf.spec();
        ensure!(spec.rate > 0 && spec.channels.count() > 0, "无效音频参数");
        let mut samples = SampleBuffer::<f32>::new(buf.capacity() as u64, spec);
        samples.copy_interleaved_ref(buf);
        // Integrate the overlapping fraction of each input frame into a 16 kHz output sample.
        for frame in samples.samples().chunks_exact(spec.channels.count()) {
            let v = frame.iter().sum::<f32>() / frame.len() as f32;
            let mut left = 16000;
            while left > 0 {
                let weight = left.min(spec.rate - phase);
                sum += weight as f32 * v;
                phase += weight;
                left -= weight;
                if phase == spec.rate {
                    w.write_sample((sum / spec.rate as f32 * 32768.) as i16)?;
                    phase = 0;
                    sum = 0.;
                }
            }
        }
    }
    let duration = w.duration() as f64 / 16000.;
    w.finalize()?;
    ensure!(duration > 0., "空录音");
    Ok(duration)
}
#[derive(Default)]
struct Meter {
    paused: AtomicBool,
    peak: AtomicU32,
    seconds: AtomicU32,
    failed: AtomicBool,
}
struct Live {
    stop: mpsc::Sender<()>,
    join: std::thread::JoinHandle<Result<()>>,
    meter: Arc<Meter>,
    id: String,
}
static LIVE: Mutex<Option<Live>> = Mutex::new(None);
fn stream<T: SizedSample + Sample + Copy>(
    device: &cpal::Device,
    cfg: &cpal::StreamConfig,
    writer: Arc<Mutex<Writer>>,
    meter: Arc<Meter>,
) -> Result<cpal::Stream>
where
    f32: FromSample<T>,
{
    let channels = cfg.channels as usize;
    let hz = cfg.sample_rate.0;
    let err = meter.clone();
    Ok(device.build_input_stream(
        cfg,
        move |input: &[T], _| {
            if meter.paused.load(Relaxed) {
                return;
            }
            let Ok(mut w) = writer.lock() else { return };
            let before = w.duration() / hz;
            let mut peak = 0f32;
            for f in input.chunks_exact(channels) {
                let v = f.iter().map(|s| s.to_sample::<f32>()).sum::<f32>() / channels as f32;
                peak = peak.max(v.abs());
                if w.write_sample((v * 32768.) as i16).is_err() {
                    meter.failed.store(true, Relaxed);
                    return;
                }
            }
            meter.peak.fetch_max((peak * 100.) as u32, Relaxed);
            let sec = w.duration() / hz;
            meter.seconds.store(sec, Relaxed);
            if sec != before && w.flush().is_err() {
                meter.failed.store(true, Relaxed);
            }
        },
        move |_| err.failed.store(true, Relaxed),
        None,
    )?)
}
pub fn start(path: std::path::PathBuf, id: String) -> Result<()> {
    let mut lock = LIVE.lock().unwrap();
    ensure!(lock.is_none(), "录音中");
    let (tx, rx) = mpsc::channel();
    let (stop, end) = mpsc::channel();
    let meter = Arc::new(Meter::default());
    let m = meter.clone();
    let join = std::thread::spawn(move || -> Result<()> {
        let device = cpal::default_host()
            .default_input_device()
            .ok_or(anyhow!("未找到麦克风，请检查系统音频设置和权限"))?;
        let config = device.default_input_config()?;
        let cfg = config.config();
        let w = Arc::new(Mutex::new(writer(&path, cfg.sample_rate.0)?));
        let st = match config.sample_format() {
            SampleFormat::F32 => stream::<f32>(&device, &cfg, w.clone(), m)?,
            SampleFormat::I16 => stream::<i16>(&device, &cfg, w.clone(), m)?,
            SampleFormat::U16 => stream::<u16>(&device, &cfg, w.clone(), m)?,
            SampleFormat::I32 => stream::<i32>(&device, &cfg, w.clone(), m)?,
            _ => anyhow::bail!("不支持的麦克风采样格式"),
        };
        st.play()?;
        tx.send(())?;
        let _ = end.recv();
        drop(st);
        w.lock().unwrap().flush()?;
        Ok(())
    });
    if rx.recv().is_err() {
        return join.join().map_err(|_| anyhow!("录音线程异常"))?;
    }
    *lock = Some(Live {
        stop,
        join,
        meter,
        id,
    });
    Ok(())
}
pub fn status(pause: Option<bool>) -> Result<serde_json::Value> {
    let lock = LIVE.lock().unwrap();
    let live = lock.as_ref().ok_or(anyhow!("当前没有录音"))?;
    let m = &live.meter;
    if let Some(p) = pause {
        m.paused.store(p, Relaxed)
    }
    Ok(
        serde_json::json!({"paused":m.paused.load(Relaxed),"level":m.peak.swap(0,Relaxed),"seconds":m.seconds.load(Relaxed),"failed":m.failed.load(Relaxed)}),
    )
}
pub fn stop(id: &str) -> Result<()> {
    let mut lock = LIVE.lock().unwrap();
    ensure!(lock.as_ref().is_some_and(|l| l.id == id), "没有对应的录音");
    let live = lock.take().unwrap();
    let _ = live.stop.send(());
    live.join.join().map_err(|_| anyhow!("录音线程异常"))??;
    Ok(())
}
pub fn active() -> bool {
    LIVE.lock().unwrap().is_some()
}

// Keep the platform output stream on its owning thread. The UI only receives a time offset.
struct Playback {
    sink: Arc<rodio::Sink>,
    origin: f64,
    done: mpsc::Sender<()>,
    join: std::thread::JoinHandle<Result<()>>,
}
static PLAYER: Mutex<Option<Playback>> = Mutex::new(None);
pub fn silence() {
    if let Some(p) = PLAYER.lock().unwrap().take() {
        p.sink.stop();
        drop(p.sink);
        let _ = p.done.send(());
        let _ = p.join.join();
    }
}
pub fn play(path: std::path::PathBuf, offset: f64) -> Result<()> {
    use rodio::Source;
    silence();
    let mut guard = PLAYER.lock().unwrap();
    let (tx, rx) = mpsc::channel();
    let (done, stop) = mpsc::channel();
    let join = std::thread::spawn(move || -> Result<()> {
        let mut decoder = rodio::Decoder::new_wav(std::io::BufReader::new(File::open(path)?))?;
        ensure!((0.0..=86400.).contains(&offset), "回放时间无效");
        if offset > 0. {
            decoder
                .try_seek(std::time::Duration::from_secs_f64(offset))
                .map_err(|_| anyhow!("回听定位失败"))?;
        }
        let (_stream, handle) = rodio::OutputStream::try_default()?;
        let sink = Arc::new(rodio::Sink::try_new(&handle)?);
        sink.append(decoder);
        tx.send(sink).map_err(|_| anyhow!("播放器已关闭"))?;
        let _ = stop.recv();
        Ok(())
    });
    match rx.recv() {
        Ok(sink) => {
            *guard = Some(Playback {
                sink,
                origin: offset,
                done,
                join,
            });
            Ok(())
        }
        Err(_) => join.join().map_err(|_| anyhow!("无法打开音频输出设备"))?,
    }
}
pub fn position() -> Option<f64> {
    PLAYER
        .lock()
        .unwrap()
        .as_ref()
        .filter(|p| !p.sink.empty())
        .map(|p| p.origin + p.sink.get_pos().as_secs_f64())
}
