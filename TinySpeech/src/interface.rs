//! What the apps call. Every error comes back as null, also a crash in here: SayPill then uses another model or tries again.
use crate::{Speech, level, text};
use std::ffi::{CStr, CString, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr::{null_mut, slice_from_raw_parts};
use tinyasr::lid::{Mode, Model};

fn safely<T>(work: impl FnOnce() -> Option<T>) -> Option<T> { catch_unwind(AssertUnwindSafe(work)).ok().flatten() }
unsafe fn string<'a>(text: *const c_char) -> Option<&'a str> { if text.is_null() { None } else { unsafe { CStr::from_ptr(text) }.to_str().ok() } }
unsafe fn sound<'a>(samples: *const f32, count: usize) -> Option<&'a [f32]> {
    if count == 0 { Some(&[]) } else if samples.is_null() { None } else { Some(unsafe { &*slice_from_raw_parts(samples, count) }) }
}
fn give(text: &str) -> Option<*mut c_char> { CString::new(text).ok().map(CString::into_raw) }

/// A language pack with the voice detection. Free it with `tinyspeech_free`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyspeech_load(pack: *const c_char, voice: *const c_char, threads: usize) -> *mut Speech {
    safely(|| unsafe { Speech::load(string(pack)?, string(voice)?, threads).ok() }).map_or(null_mut(), |s| Box::into_raw(Box::new(s)))
}
/// The text of a recording with 16,000 samples a second. Free it with `tinyspeech_free_text`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyspeech_transcribe(speech: *const Speech, samples: *const f32, count: usize, language: *const c_char) -> *mut c_char {
    safely(|| unsafe {
        let (words, _) = speech.as_ref()?.transcribe(sound(samples, count)?, string(language)?).ok()?;
        give(&text(&words))
    }).unwrap_or(null_mut())
}
/// The same, and in the lines after the text when each word was said: start, end and the word, with tabs between them.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyspeech_transcribe_timed(speech: *const Speech, samples: *const f32, count: usize, language: *const c_char) -> *mut c_char {
    safely(|| unsafe {
        let (words, _) = speech.as_ref()?.transcribe(sound(samples, count)?, string(language)?).ok()?;
        give(&(text(&words) + &words.iter().map(|w| format!("\n{:.2}\t{:.2}\t{}", w.start, w.end, w.text)).collect::<String>()))
    }).unwrap_or(null_mut())
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyspeech_free(speech: *mut Speech) { if !speech.is_null() { safely(|| { drop(unsafe { Box::from_raw(speech) }); Some(()) }); } }

/// Hears which language someone speaks. Free it with `tinyspeech_ear_free`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyspeech_ear_load(ear: *const c_char, voice: *const c_char) -> *mut Model {
    safely(|| unsafe {
        let mut model = Model::from_file(string(ear)?).ok()?;
        model.set_vad(&std::fs::read(string(voice)?).ok()?).ok()?;
        Some(Box::into_raw(Box::new(model)))
    }).unwrap_or(null_mut())
}
/// One of `languages` ("en,tr"), or null if nobody speaks. Also one of `others`, if it is more than `lead` times as likely. Free it with `tinyspeech_free_text`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyspeech_language(ear: *const Model, samples: *const f32, count: usize, languages: *const c_char, others: *const c_char, lead: f32) -> *mut c_char {
    safely(|| unsafe {
        let (model, own, others) = (ear.as_ref()?, string(languages)?.split(',').collect::<Vec<_>>(), string(others)?);
        let sound = sound(samples, count)?;
        let louder = level(&sound[..sound.len().min(30 * crate::RATE)]);
        let speech = model.speech(&louder).unwrap_or(louder);
        if speech.is_empty() { return None; }
        let all = model.predict_parallel(&speech, Mode::Fast);
        let best = |some: &[f32], codes: &[&str]| codes.iter().filter_map(|c| Some((c.to_string(), some[model.languages().iter().position(|l| l == c)?]))).max_by(|a, b| a.1.total_cmp(&b.1));
        let (_, sure) = best(&all, &own)?;
        if let Some((other, p)) = best(&all, &others.split(',').collect::<Vec<_>>()) { if p > lead * sure { return give(&other); } }
        give(&best(&model.restrict(&all, &own), &own)?.0)
    }).unwrap_or(null_mut())
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyspeech_ear_free(ear: *mut Model) { if !ear.is_null() { safely(|| { drop(unsafe { Box::from_raw(ear) }); Some(()) }); } }

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyspeech_free_text(text: *mut c_char) { if !text.is_null() { drop(unsafe { CString::from_raw(text) }); } }
