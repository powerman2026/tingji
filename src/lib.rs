//! Reference alignment for a single meeting. Use half-open time ranges in milliseconds.
//! Input tokens must have meaningful timestamps. Never assign an entire mixed utterance.
use std::collections::BTreeMap;
use std::ops::Range;

#[derive(Debug)]
pub struct Turn {
    pub speaker: u32,
    pub ms: Range<u64>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Attribution {
    Speaker(u32),
    Overlap,
    Uncertain,
}

/// Conservative baseline. Thresholds are provisional and must be evaluated on real audio.
pub fn attribute(token: Range<u64>, turns: &[Turn]) -> Attribution {
    if token.is_empty() {
        return Attribution::Uncertain;
    }
    let mut spans: Vec<_> = turns
        .iter()
        .filter_map(|t| {
            let start = token.start.max(t.ms.start);
            let end = token.end.min(t.ms.end);
            (start < end).then_some((start, end, t.speaker))
        })
        .collect();
    spans.sort_unstable();
    let mut covered = BTreeMap::<u32, u64>::new();
    let mut last_end = token.start;
    let mut last_id = None;
    for (start, end, id) in spans {
        if start < last_end && last_id != Some(id) {
            return Attribution::Overlap;
        }
        *covered.entry(id).or_default() += end.saturating_sub(start.max(last_end));
        last_end = last_end.max(end);
        last_id = Some(id);
    }
    for (id, duration) in covered {
        if u128::from(duration) * 10 >= u128::from(token.end - token.start) * 7 {
            return Attribution::Speaker(id);
        }
    }
    Attribution::Uncertain
}

#[cfg(test)]
mod tests {
    use super::{Attribution::*, Turn, attribute};
    fn turn(speaker: u32, start: u64, end: u64) -> Turn {
        Turn {
            speaker,
            ms: start..end,
        }
    }
    #[test]
    fn boundary() {
        let turns = [turn(2, 100, 200), turn(1, 0, 100)];
        assert_eq!(attribute(0..100, &turns), Speaker(1));
        assert_eq!(attribute(100..200, &turns), Speaker(2));
        assert_eq!(attribute(50..150, &turns), Uncertain);
        assert_eq!(attribute(70..170, &turns), Speaker(2));
    }
    #[test]
    fn simultaneous() {
        assert_eq!(
            attribute(0..100, &[turn(1, 0, 100), turn(2, 10, 20)]),
            Overlap
        );
    }
    #[test]
    fn missing() {
        assert_eq!(attribute(0..100, &[]), Uncertain);
        assert_eq!(attribute(1..1, &[turn(1, 0, 100)]), Uncertain);
    }
    #[test]
    fn repeated_windows() {
        assert_eq!(
            attribute(0..100, &[turn(1, 0, 50), turn(1, 0, 50)]),
            Uncertain
        );
        assert_eq!(
            attribute(0..100, &[turn(1, 0, 50), turn(1, 40, 80)]),
            Speaker(1)
        );
    }
}

/// Preserve complete speaker lines where possible when preparing summary requests.
pub fn chunks(text: &str, limit: usize) -> Vec<String> {
    assert!(limit > 0);
    let mut parts = vec![];
    let mut part = String::new();
    let mut count = 0;
    for line in text.split_inclusive('\n') {
        if count > 0 && count + line.chars().count() > limit {
            parts.push(std::mem::take(&mut part));
            count = 0;
        }
        for c in line.chars() {
            if count == limit {
                parts.push(std::mem::take(&mut part));
                count = 0;
            }
            part.push(c);
            count += 1;
        }
    }
    if !part.is_empty() {
        parts.push(part);
    }
    parts
}
#[test]
fn summary_segments() {
    let t = "一二三\n四五六七八九\n十";
    let parts = chunks(t, 4);
    assert_eq!(parts.concat(), t);
    assert!(parts.iter().all(|p| p.chars().count() <= 4));
}
