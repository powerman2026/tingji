import { createApp, reactive, computed, ref, onMounted, nextTick } from "vue";
import {
  AudioLines,
  Mic,
  Square,
  Pause,
  Play,
  Settings2,
  FolderOpen,
  Search,
  Copy,
  ChevronDown,
  Pencil,
  FileAudio,
  RotateCcw,
  Trash2,
  X,
  ShieldCheck,
  UserRound,
  Download,
  Check,
  Clock3,
  ChevronRight,
} from "lucide-vue-next";
const api = window.__TAURI__.core;
const rpc = (op, args = {}) => api.invoke("call", { op, args });
const defaults = {
  base: "http://127.0.0.1:3425/v1",
  model: "devin/swe-2-1",
  automatic: false,
};
const app = createApp({
  render,
  setup() {
    const s = reactive({
      list: [],
      id: "",
      q: "",
      phase: "正在载入",
      tab: 0,
      dialog: "",
      name: "",
      speaker: null,
      config: defaults,
      form: {},
      count: -1,
      notice: "",
      warn: "",
      menu: false,
      record: false,
      meter: {},
      time: 0,
      playing: false,
    });

    const m = computed(() => s.list.find((x) => x.id === s.id));
    const stamp = (t) =>
      [
        ...(t >= 3600 ? [Math.floor(t / 3600)] : []),
        Math.floor(t / 60) % 60,
        Math.floor(t) % 60,
      ]
        .map((x) => String(x).padStart(2, "0"))
        .join(":");
    const date = (t) =>
      new Date(t * 1000).toLocaleString("zh-CN", {
        month: "short",
        day: "numeric",
        hour: "2-digit",
        minute: "2-digit",
        hour12: false,
      });
    const name = (n, item = m.value) =>
      item.names[n] || (n ? "发言人 " + n : "重叠发言");
    const text = (item) =>
      item.lines
        .map(
          (l) =>
            "[" + stamp(l.start) + "] " + name(l.speaker, item) + "：" + l.text,
        )
        .join("\n");
    const filtered = computed(() =>
      s.list.filter(
        (x) =>
          !s.q ||
          (x.title + x.summary + text(x))
            .toLowerCase()
            .includes(s.q.toLowerCase()),
      ),
    );
    const rows = computed(
      () =>
        m.value?.summary
          .split("\n")
          .filter((l) => l.trim())
          .map((line) => {
            const match = line.match(/\[(\d{1,2}:\d{2}(?::\d{2})?)\]/);
            return {
              line,
              heading: /^(会议概览|关键结论|行动事项)[：:]?$/.test(line.trim()),
              t: match
                ? match[1].split(":").reduce((v, x) => v * 60 + Number(x), 0)
                : null,
            };
          }) || [],
    );
    const people = computed(
      () => new Set(m.value?.lines.map((l) => l.speaker).filter(Boolean)).size,
    );
    const file = computed(() => (m.value?.file ? m.value.file : ""));
    let notifyTimer, timer;
    function toast(t) {
      s.notice = t;
      clearTimeout(notifyTimer);
      notifyTimer = setTimeout(() => (s.notice = ""), 4000);
    }
    function modal(d) {
      if (s.dialog === "settings") s.form = {};
      s.dialog = d;
      s.warn = "";
      s.menu = false;
    }
    function select(id) {
      silence();
      s.time = 0;
      s.playing = false;
      s.id = id;
      s.tab = 0;
      s.menu = false;
    }
    async function refresh() {
      s.list = await rpc("list");
      if (!m.value) select(s.list[0]?.id);
    }
    async function job(phase, fn) {
      if (s.phase) return;
      s.phase = phase;
      s.warn = "";
      try {
        await fn();
      } catch (e) {
        s.warn = String(e);
        try {
          await refresh();
        } catch {}
      } finally {
        s.phase = "";
      }
    }
    onMounted(async () => {
      s.phase = "";
      await job("加载中", async () => {
        s.config = await rpc("init");
        await refresh();
      });
    });
    function settings() {
      s.form = { ...s.config, key: "", clear: false };
      modal("settings");
    }
    function save(test = false) {
      job(test ? "连接中" : "保存中", async () => {
        let c = await rpc(test ? "test" : "settings", {
          ...s.form,
          key: s.form.clear ? "" : s.form.key,
        });
        if (test) {
          toast("连接成功");
          return;
        }
        s.config = c;
        s.form = {};
        modal("");
        toast("总结设置已保存");
      });
    }
    let playTimer,
      version = 0;
    async function silence() {
      version++;
      clearInterval(playTimer);
      if (s.playing) {
        s.playing = false;
        await rpc("silence");
      }
    }
    async function play(t) {
      const was = s.playing;
      await silence();
      if (t === undefined && was) return;
      const mine = version;
      try {
        s.time = t ?? s.time;
        await rpc("play", { id: s.id, time: s.time });
        if (mine !== version) return;
        s.playing = true;
        playTimer = setInterval(async () => {
          const pos = await rpc("position");
          if (mine !== version) return;
          if (pos === null) {
            s.time = 0;
            await silence();
          } else s.time = pos;
        }, 200);
      } catch (e) {
        toast("无法回放 · " + e);
      }
    }
    function rename(n) {
      s.speaker = n;
      s.name = n == null ? m.value.title : name(n);
      modal("name");
    }
    function modify(op) {
      job("正在保存", async () => {
        if (op === "remove") await silence();
        await rpc(op, { id: s.id, name: s.name, speaker: s.speaker });
        modal("");
        await refresh();
      });
    }
    async function summarize(auto) {
      modal("");
      s.tab = 0;
      if (auto)
        s.config = await rpc("settings", { ...s.config, automatic: true });
      s.phase = "正在生成纪要";
      await rpc("summary", {
        id: s.id,
        base: s.config.base,
        model: s.config.model,
      });
      await refresh();
    }
    const summary = (auto = false) => job("生成纪要", () => summarize(auto));
    async function transcribe(count = -1) {
      modal("");
      s.phase = "本地识别发言人和文字";
      await refresh();
      await rpc("asr", { id: s.id, count });
      await refresh();
      s.tab = 1;
      if (s.config.automatic) await summarize(false);
      else modal("summary");
    }
    function pick(demo = false) {
      job("导入音频", async () => {
        const item = await rpc(demo === true ? "demo" : "pick");
        if (item) {
          s.q = "";
          select(item.id);
          await transcribe();
        }
      });
    }
    function start() {
      job("启动麦克风", async () => {
        modal("");
        await silence();
        const item = await rpc("start", {
          title: "会议 " + date(Date.now() / 1000),
        });
        s.q = "";
        select(item.id);
        s.meter = { level: 0, seconds: 0, paused: false };
        s.record = true;
        timer = setInterval(async () => {
          if (s.phase || !s.record) return;
          try {
            const v = await rpc("meter");
            if (!s.record) return;
            s.meter = v;
            if (v.failed) {
              toast("麦克风或写入中断，正在保存已有录音");
              finish();
            }
          } catch (e) {
            s.warn = String(e);
          }
        }, 180);
      });
    }
    function finish() {
      job("保存录音", async () => {
        clearInterval(timer);
        try {
          await rpc("stop", { id: s.id });
        } finally {
          s.record = false;
        }
        await transcribe();
      });
    }
    function pause() {
      job("更新录音", async () => {
        s.meter = await rpc("pause", { paused: !s.meter.paused });
      });
    }
    async function copy() {
      const t = s.tab ? text(m.value) : m.value.summary;
      try {
        await navigator.clipboard.writeText(t);
        toast("已复制");
      } catch {
        const x = document.createElement("textarea");
        x.value = t;
        document.body.appendChild(x);
        x.select();
        toast(document.execCommand("copy") ? "已复制" : "请手动复制");
        x.remove();
      }
    }
    function bar(i) {
      const p = i / 84;
      return (
        4 +
        Math.pow(Math.sin(p * Math.PI), 2) *
          90 *
          (0.17 + Math.abs(Math.cos(p * 34) * Math.sin(p * 96))) *
          (s.record
            ? s.meter.paused
              ? 0
              : Math.min(1, s.meter.level * 0.06)
            : 1) +
        "px"
      );
    }
    return {
      s,
      m,
      people,
      filtered,
      rows,
      file,
      stamp,
      name,
      date,
      select,
      settings,
      save,
      modal,
      play,
      rename,
      modify,
      pick,
      start,
      finish,
      pause,
      copy,
      summary,
      bar,
      defaults,
      job,
      transcribe,
      toast,
    };
  },
});
for (const [k, c] of Object.entries({
  AudioLines,
  Mic,
  Square,
  Pause,
  Play,
  Settings2,
  FolderOpen,
  Search,
  Copy,
  ChevronDown,
  Pencil,
  FileAudio,
  RotateCcw,
  Trash2,
  X,
  ShieldCheck,
  UserRound,
  Download,
  Check,
  Clock3,
  ChevronRight,
}))
  app.component("I" + k, c);
app.mount("#app");
