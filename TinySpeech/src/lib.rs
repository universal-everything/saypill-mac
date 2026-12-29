//! TinyASR for SayPill, so that no spoken sentence is left out.
//! TinyASR's decoder sometimes stays silent although someone speaks. Its words have times and its voice detection says
//! where someone speaks, so speech without words is found here and heard again on its own.
mod interface;
use tinyasr::{Models, Transcription, Vad, VadState, Word};

pub const RATE: usize = 16_000;
const STEP: usize = 512;
/// Silence before the first word. Without it TinyASR often misses the first sentence.
const LEAD: usize = RATE / 2;
/// Speech without words that is longer than this is heard again.
const MISSED: f32 = 0.6;

/// Speech that stays without words after every try and is longer than this is shown as a gap.
const UNHEARD: f32 = 3.0;
pub const GAP: &str = "[…]";

pub struct Speech { pub models: Models, pub vad: Vad }

#[derive(Default, Debug, Clone)]
pub struct Report { pub gaps: usize, pub filled: usize, pub open: Vec<(f32, f32)> }

impl Speech {
    pub fn load(asr: &str, vad: &str, threads: usize) -> Result<Speech, String> {
        let bytes = std::fs::read(vad).map_err(|e| e.to_string())?;
        let mut models = Models::load_file(asr, vad)?;
        models.set_threads(threads);
        Ok(Speech { models, vad: Vad::from_onnx(&bytes)? })
    }
    /// The words of `pcm`, with times from its start. `lead`: silence before it.
    pub fn once(&self, pcm: &[f32], lang: &str, lead: usize, beam: usize) -> Result<Vec<Word>, String> {
        let mut x = vec![0.0; lead];
        x.extend_from_slice(pcm);
        x.resize(x.len() + LEAD, 0.0);
        let mut t = Transcription::new(&self.models, lang, beam)?;
        t.push(&x);
        t.finish();
        let shift = lead as f32 / RATE as f32;
        Ok(t.flatten().map(|mut w| { w.start = (w.start - shift).max(0.0); w.end = (w.end - shift).max(0.0); w }).collect())
    }
    /// Is someone speaking, for every 32 ms.
    pub fn voice(&self, pcm: &[f32]) -> Vec<bool> {
        let mut st = VadState::new();
        for _ in 0..8 { self.vad.chunk(&mut st, &[0.0; STEP]); }
        let mut on = false;
        pcm.chunks(STEP).map(|c| {
            let mut x = [0.0; STEP];
            x[..c.len()].copy_from_slice(c);
            let p = self.vad.chunk(&mut st, &x);
            on = p > 0.5 || (on && p > 0.35);
            on
        }).collect()
    }
    pub fn transcribe(&self, pcm: &[f32], lang: &str) -> Result<(Vec<Word>, Report), String> {
        let louder = level(pcm);
        let pcm = &louder[..];
        let voice = self.voice(&level_by_part(pcm));
        let mut words = self.once(pcm, lang, LEAD, 4)?;
        let mut report = Report::default();
        // speech that stayed without words also after a new try
        let mut given_up: Vec<(f32, f32)> = Vec::new();
        for _ in 0..200 {
            let Some((from, to)) = missed(&words, &voice, pcm.len() as f32 / RATE as f32).into_iter()
                .find(|g| !given_up.iter().any(|h| h.0 < g.1 && g.0 < h.1)) else { break };
            report.gaps += 1;
            let mut best: Vec<Word> = Vec::new();
            let left = |ws: &[Word]| missed(ws, &voice, to).iter().map(|g| g.1.min(to) - g.0.max(from)).filter(|s| *s > 0.0).sum::<f32>();
            // alone first, then with some of what was said around it, which often wakes the decoder
            for (before, after, lead, beam) in [(0.0, 0.0, LEAD, 4), (0.3, 0.3, RATE, 4), (3.0, 0.5, LEAD, 4), (0.5, 3.0, LEAD, 4), (1.5, 1.5, LEAD, 1), (6.0, 6.0, LEAD, 8)] {
                let first = (from - before).max(0.0);
                let (a, b) = ((first * RATE as f32) as usize, (((to + after) * RATE as f32) as usize).min(pcm.len()));
                let new: Vec<Word> = self.once(&level(&pcm[a..b]), lang, lead, beam)?.into_iter()
                    .map(|mut w| { w.start += first; w.end += first; w })
                    .filter(|w| { let m = (w.start + w.end) / 2.0; m > from && m < to }).collect();
                if !new.is_empty() && (best.is_empty() || left(&new) < left(&best) - 0.3) { best = new; }
                if !best.is_empty() && left(&best) < 0.3 { break; }
            }
            if best.is_empty() { given_up.push((from, to)); report.open.push((from, to)); continue; }
            let at = words.iter().position(|w| w.start >= from).unwrap_or(words.len());
            without_repeats(&mut best, &words[..at], &words[at..]);
            if best.is_empty() { given_up.push((from, to)); continue; }
            report.filled += 1;
            words.splice(at..at, best);
            words.sort_by(|a, b| a.start.total_cmp(&b.start));
            // whatever is still open in there was tried
            for g in missed(&words, &voice, pcm.len() as f32 / RATE as f32) { if g.0 >= from - 0.1 && g.1 <= to + 0.1 && g.1 - g.0 > 0.8 * (to - from) { given_up.push(g); report.open.push(g); } }
        }
        // nobody should send a text without noticing that words are missing
        let last = missed(&words, &voice, pcm.len() as f32 / RATE as f32);
        for (from, to) in last.into_iter().filter(|g| spoken(&voice, *g) > UNHEARD).rev() {
            let at = words.iter().position(|w| w.start >= from).unwrap_or(words.len());
            words.insert(at, Word { text: GAP.into(), start: from, end: to, join: false });
        }
        Ok((words, report))
    }
}

/// Quiet recordings at a normal level: the voice detection misses very quiet speech.
pub(crate) fn level(pcm: &[f32]) -> Vec<f32> {
    // the loud parts of the speech, without single clicks
    let mut parts: Vec<f32> = pcm.chunks(STEP).map(|c| (c.iter().map(|v| v * v).sum::<f32>() / c.len() as f32).sqrt()).collect();
    parts.sort_by(f32::total_cmp);
    let loud = parts.get(parts.len() * 95 / 100).copied().unwrap_or(0.0);
    let gain = if loud > 0.0 { (0.1 / loud).clamp(1.0, 100.0) } else { 1.0 };
    pcm.iter().map(|v| (v * gain).clamp(-1.0, 1.0)).collect()
}

/// The same for every two seconds, only to find speech: someone may turn away from the microphone.
fn level_by_part(pcm: &[f32]) -> Vec<f32> {
    pcm.chunks(2 * RATE).flat_map(level).collect()
}

/// How long it takes at least to say a word. The times of long words and numbers are often too short.
fn spoken_for(word: &str) -> f32 {
    word.chars().map(|c| if c.is_numeric() { 0.3 } else if c.is_alphabetic() { 0.055 } else { 0.0 }).sum()
}

/// Words at the edges that were written already.
fn without_repeats(new: &mut Vec<Word>, before: &[Word], after: &[Word]) {
    fn plain(w: &Word) -> String { w.text.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect() }
    for n in (1..=3.min(new.len()).min(before.len())).rev() {
        if (0..n).all(|i| plain(&new[i]) == plain(&before[before.len() - n + i])) { new.drain(..n); break; }
    }
    for n in (1..=3.min(new.len()).min(after.len())).rev() {
        let k = new.len() - n;
        if (0..n).all(|i| plain(&new[k + i]) == plain(&after[i])) { new.truncate(k); break; }
    }
}

/// Seconds of speech in a part.
fn spoken(voice: &[bool], (from, to): (f32, f32)) -> f32 {
    let step = STEP as f32 / RATE as f32;
    let (i, j) = ((from / step) as usize, ((to / step) as usize).min(voice.len()));
    voice.get(i..j).map_or(0, |v| v.iter().filter(|v| **v).count()) as f32 * step
}

/// Where someone speaks, but no words were written: from the end of one word to the start of the next.
fn missed(words: &[Word], voice: &[bool], length: f32) -> Vec<(f32, f32)> {
    let mut out = Vec::new();
    let mut from = 0.0f32;
    for (start, end) in words.iter().map(|w| (w.start, w.end.max(w.start + spoken_for(&w.text)))).chain([(length, length)]) {
        if start > from {
            if spoken(voice, (from, start)) >= MISSED { out.push((from, start)); }
        }
        from = from.max(end);
    }
    out
}

pub fn text(words: &[Word]) -> String {
    let mut s = String::new();
    for w in words { if !w.join && !s.is_empty() { s.push(' '); } s.push_str(&w.text); }
    s
}

#[cfg(test)]
mod tests {
    use super::*;
    fn word(text: &str, start: f32, end: f32) -> Word { Word { text: text.into(), start, end, join: false } }
    fn voice(parts: &[(f32, f32)], length: f32) -> Vec<bool> { (0..(length / 0.032) as usize).map(|i| parts.iter().any(|p| i as f32 * 0.032 >= p.0 && (i as f32 * 0.032) < p.1)).collect() }

    #[test]
    fn speech_without_words_is_found() {
        let v = voice(&[(0.5, 2.0), (4.0, 8.0)], 10.0);
        assert_eq!(missed(&[word("Hello", 0.6, 1.0), word("there.", 1.4, 2.0)], &v, 10.0), [(2.0, 10.0)]);
        assert_eq!(missed(&[], &v, 10.0), [(0.0, 10.0)]);
        assert!(missed(&[], &voice(&[], 10.0), 10.0).is_empty());
    }
    #[test]
    fn long_numbers_need_time() { assert!(missed(&[word("1889.", 0.1, 0.3), word("was", 1.5, 1.7)], &voice(&[(0.1, 1.7)], 1.8), 1.8).is_empty()); }
    #[test]
    fn nothing_twice() {
        let mut new = vec![word("gada.", 1.0, 1.2), word("Jūras", 1.3, 1.5), word("Vieta.", 1.6, 1.8)];
        without_repeats(&mut new, &[word("gada", 0.5, 0.9)], &[word("vieta", 1.9, 2.0)]);
        assert_eq!(text(&new), "Jūras");
    }
    #[test]
    fn quiet_speech_gets_louder_and_silence_stays() {
        assert!(level(&[0.001; 16_000])[0] > 0.09);
        assert_eq!(level(&[0.0; 16_000])[0], 0.0);
        assert_eq!(level(&[0.5; 16_000])[0], 0.5);
    }
}
