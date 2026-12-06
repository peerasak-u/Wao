//! The C ABI of `include/wao_typhoon.h` over the typhoon-asr engine.

use std::ffi::{c_char, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::Path;
use std::sync::{Arc, RwLock};

use serde::Serialize;
use typhoon_asr::{pipeline, pool, Boost, Entry, Hit, Model};

/// The engine's front end needs at least one 25 ms window; a tenth of a second holds no word anyway.
const MIN_SAMPLES: usize = 1600;

pub struct WaoTyphoon {
    model: Model,
    keywords: RwLock<Arc<Vec<Entry>>>,
}

#[derive(Serialize, Default, Debug)]
pub struct Output {
    pub base: String,
    pub hits: Vec<Hit>,
    pub tokens: Vec<usize>,
    pub feature_seconds: f64,
    pub encoder_seconds: f64,
    pub decoder_seconds: f64,
    pub keyword_seconds: f64,
}

impl WaoTyphoon {
    /// With no `threshold`, a model that writes no keywords: it needs no tokenizer, verifiers or transliterator.
    pub fn load(directory: &Path, threshold: Option<f32>) -> Result<Self, String> {
        // One thread: Accelerate does the matrix work, more pool threads mostly spin, and with a pool the engine
        // raises the calling thread's QoS for good, which here is one of Swift's shared ones.
        pool::init(1);
        let mut model = Model::load(directory).map_err(|e| format!("{e:#}"))?;
        let Some(threshold) = threshold else {
            model.booster = None;
            return Ok(WaoTyphoon { model, keywords: RwLock::default() });
        };
        let booster = model.booster.as_mut().ok_or("no tokenizer.json or no CTC head")?;
        if booster.verifier.is_none() || booster.stage1.is_none() {
            return Err("no keyword verifier".into());
        }
        if booster.translit.is_none() {
            return Err("no transliterator".into());
        }
        booster.cfg.theta = Some(threshold);
        booster.cfg.theta_latin = Some(threshold);
        Ok(WaoTyphoon { model, keywords: RwLock::default() })
    }

    pub fn set_keywords(&self, json: &str) -> Result<(), String> {
        let entries: Vec<Entry> = serde_json::from_str(json).map_err(|e| e.to_string())?;
        *self.keywords.write().unwrap_or_else(|e| e.into_inner()) = Arc::new(entries);
        Ok(())
    }

    fn keywords(&self) -> Arc<Vec<Entry>> {
        self.keywords.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn warm(&self) {
        let Some(booster) = &self.model.booster else { return };
        for entry in self.keywords().iter() {
            booster.aliases(&entry.text);
        }
    }

    pub fn transcribe(&self, samples: &[f32], boost: bool) -> Result<Output, String> {
        if samples.len() < MIN_SAMPLES {
            return Ok(Output::default());
        }
        let entries = self.keywords();
        let boost = (boost && !entries.is_empty() && self.model.booster.is_some()).then(|| Boost { keywords: &[], tau: None, entries: Some(entries.as_slice()) });
        let t = self.model.transcribe_boosted(samples, boost).map_err(|e| format!("{e:#}"))?;
        // What the spans count: the decoded characters before any keyword is written in.
        let base = pipeline::token_char_spans(&self.model.tokenizer, &t.tokens).0.into_iter().collect();
        Ok(Output {
            base,
            hits: t.keywords,
            tokens: t.tokens,
            feature_seconds: t.timing.feat_ms / 1e3,
            encoder_seconds: t.timing.enc_ms / 1e3,
            decoder_seconds: t.timing.dec_ms / 1e3,
            keyword_seconds: t.timing.kws_ms / 1e3,
        })
    }
}

fn c_string(s: &str) -> *mut c_char {
    CString::new(s.replace('\0', "")).map_or(std::ptr::null_mut(), CString::into_raw)
}

/// Runs `f`, turning an error or a panic into a message in `*error`.
fn guarded<T>(error: *mut *mut c_char, f: impl FnOnce() -> Result<T, String>) -> Option<T> {
    let message = match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(value)) => return Some(value),
        Ok(Err(message)) => message,
        Err(panic) => {
            let text = panic.downcast_ref::<&str>().map(|s| s.to_string()).or_else(|| panic.downcast_ref::<String>().cloned());
            format!("engine panicked: {}", text.unwrap_or_default())
        }
    };
    if !error.is_null() {
        // SAFETY: a non-null `error` points at a writable pointer, by the header's contract
        unsafe { *error = c_string(&message) };
    }
    None
}

/// SAFETY: `s` is a NUL-terminated string, by the header's contract.
unsafe fn text<'a>(s: *const c_char) -> Result<&'a str, String> {
    if s.is_null() {
        return Err("null string".into());
    }
    CStr::from_ptr(s).to_str().map_err(|e| e.to_string())
}

/// # Safety
/// As `wao_typhoon.h` says.
#[no_mangle]
pub unsafe extern "C" fn wao_typhoon_load(directory: *const c_char, threshold: f32, error: *mut *mut c_char) -> *mut WaoTyphoon {
    guarded(error, || WaoTyphoon::load(Path::new(text(directory)?), Some(threshold))).map_or(std::ptr::null_mut(), |m| Box::into_raw(Box::new(m)))
}

/// # Safety
/// As `wao_typhoon.h` says.
#[no_mangle]
pub unsafe extern "C" fn wao_typhoon_load_plain(directory: *const c_char, error: *mut *mut c_char) -> *mut WaoTyphoon {
    guarded(error, || WaoTyphoon::load(Path::new(text(directory)?), None)).map_or(std::ptr::null_mut(), |m| Box::into_raw(Box::new(m)))
}

/// # Safety
/// As `wao_typhoon.h` says.
#[no_mangle]
pub unsafe extern "C" fn wao_typhoon_free(model: *mut WaoTyphoon) {
    if !model.is_null() {
        drop(Box::from_raw(model));
    }
}

/// # Safety
/// As `wao_typhoon.h` says.
#[no_mangle]
pub unsafe extern "C" fn wao_typhoon_set_keywords(model: *mut WaoTyphoon, json: *const c_char, error: *mut *mut c_char) -> bool {
    guarded(error, || model.as_ref().ok_or("null model")?.set_keywords(text(json)?)).is_some()
}

/// # Safety
/// As `wao_typhoon.h` says.
#[no_mangle]
pub unsafe extern "C" fn wao_typhoon_warm(model: *const WaoTyphoon) {
    guarded(std::ptr::null_mut(), || {
        model.as_ref().ok_or("null model")?.warm();
        Ok(())
    });
}

/// # Safety
/// As `wao_typhoon.h` says.
#[no_mangle]
pub unsafe extern "C" fn wao_typhoon_transcribe(model: *const WaoTyphoon, samples: *const f32, count: usize, boost: bool, error: *mut *mut c_char) -> *mut c_char {
    guarded(error, || {
        let samples = if samples.is_null() { &[][..] } else { std::slice::from_raw_parts(samples, count) };
        let output = model.as_ref().ok_or("null model")?.transcribe(samples, boost)?;
        serde_json::to_string(&output).map_err(|e| e.to_string())
    })
    .map_or(std::ptr::null_mut(), |json| c_string(&json))
}

/// # Safety
/// As `wao_typhoon.h` says.
#[no_mangle]
pub unsafe extern "C" fn wao_typhoon_string_free(string: *mut c_char) {
    if !string.is_null() {
        drop(CString::from_raw(string));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_missing_model_is_an_error_not_a_crash() {
        let mut error = std::ptr::null_mut();
        let dir = CString::new("/nonexistent").unwrap();
        // SAFETY: valid pointers, and the returned string is freed once
        unsafe {
            assert!(wao_typhoon_load(dir.as_ptr(), 0.8, &mut error).is_null());
            assert!(CStr::from_ptr(error).to_str().unwrap().contains("config.json"));
            wao_typhoon_string_free(error);
            assert!(wao_typhoon_load_plain(dir.as_ptr(), &mut error).is_null());
            assert!(CStr::from_ptr(error).to_str().unwrap().contains("config.json"));
            wao_typhoon_string_free(error);
            wao_typhoon_free(std::ptr::null_mut());
            wao_typhoon_warm(std::ptr::null());
        }
    }

    #[test]
    fn a_panic_becomes_the_error_message() {
        let mut error = std::ptr::null_mut();
        assert!(guarded::<()>(&mut error, || panic!("boom")).is_none());
        // SAFETY: `guarded` just wrote it
        unsafe {
            assert_eq!(CStr::from_ptr(error).to_str().unwrap(), "engine panicked: boom");
            wao_typhoon_string_free(error);
        }
    }
}
