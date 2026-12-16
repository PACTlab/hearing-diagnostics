# Hearing Diagnostics — To-Do Before Real Data Collection

_Last updated: 2026-12-16_

Items marked **(confirm)** may already be done — verify against the current repo.

---

## Tier 1 — Hardware verification (blocks everything)

### Done (2026-12-16)
- [x] **AD delay** — 98 samples at fs = 48828.125 Hz (2.007 ms), both channels, zero jitter, non-inverted. (`rigcheck_loopback`)
  - [x] `config.hardware.ad_delay_samples = 98`, `ad_delay_fs_hz = 48828.125`; read via `config_ad_delay` (errors on fs mismatch). `tdt_init` updated.
  - [x] ABR: delay compensation on (`abr_run`). Pre-2026-12-16 ABR data are 2.007 ms late (no `ad_delay_compensated` field).
  - [ ] DPOAE: switch to `config_ad_delay` / delay compensation.
  - [x] Circuit rate confirmed 48828.125 Hz (`GetSFreq`). `load_play_circuit` returned the nominal 50000 from a lookup table; now reads `GetSFreq`. Only the rig-check scripts used `tdt.fs` — measures and calibrations used the correct `params.fs`.
- [x] **Level at 0 dB attenuation** — loopback gain +13.97 dB (x5 DAC scaling, ADC in volts confirmed). Loaded output not checked (no T-connector; probe-cal covers it).
- [x] **Attenuator accuracy** — within 0.03 dB to 70 dB; 0.1 dB steps exact. Above 80 dB, a constant ~4 µV (~−121 dB re full scale) antiphase leak: +0.07 / +0.20 / +0.75 / +2.72 dB error at 80 / 90 / 100 / 110 dB. Same on both channels.
  - [ ] Optional: locate leak (unplug Out-A end, check SNR column flat ~26 dB → internal DAC→ADC, attenuator fine).
- [x] **Acoustic delay** — onset 51 samples = 1.044 ms, both drivers (coupler click, SNR 60–65 dB; phase-slope ~1.12 ms). (`rigcheck_acoustic_delay`)
  - [x] `config.equipment.probe.acoustic_delay_ms = [1.044 1.044]` + source; read only through `config_probe_acoustic_delay`.
  - [x] ABR: saves `t_ms` (electrical) + `t_ms_acoustic`; `params.latency_ref` switches display only; baseline taken before electrical onset. Mapping centralised in `probe_driver_for_ear`.
  - [ ] Add `params.latency_ref = 'acoustic';` to `abr_default_params`.
  - [ ] DPOAE: reference primary phases at probe tip (cal-based) for DP group delay; scalar delay as first approximation. Ear-cal/probe-cal: do NOT subtract.
- [~] **Mic chain** — box 1x ↔ config 0.5 V/Pa interpretation confirmed; box 10x = clean +20.3 dB. Probe mic reads 1.6 dB low vs reference 1/4" mic (1.97 mV/Pa): implied 0.418 V/Pa. Max output ~104.5 dB SPL at 977 Hz (nominal "1 kHz" under the old fs) in coupler, 0 dB atten.
  - [ ] Confirm offset: 2–3 reinsertions, 20 dB atten, 250/500/2k/4k Hz.
  - [ ] If stable: set `config.equipment.probe.mic_sens_v_per_pa = 0.0418` (BARE sensitivity — schema 2 keeps the fixed 10x in `amp_fixed_gain_db = 20`; do NOT enter 0.418). Set `mic_sens_source = 'measured 2026-12-16 vs 1/4" ref mic (1.97 mV/Pa), coupler, 1 kHz; absorbs amp fixed-gain tolerance'`. Re-run probe-cal and ear-cals (probe-cal lookup should reject old cals automatically on sensitivity change).

### Remaining
- [ ] **Channel crosstalk** — drive A / record B and vice versa (matters for DPOAE f1/f2 on separate drivers).
- [ ] **Electrode amp chain** — inject a known µV-level sinusoid (via divider) into the bioamp; confirm `* 1e6` conversion in `abr_run`; shorted-input noise floor.
- [ ] **System distortion floor** — DPOAE level series in a coupler at highest planned primary levels; determine max usable level.

## Tier 2 — Validating what's built

### ABR
- [ ] Re-run on self with proper electrode prep (abrade, paste, impedance < ~5 kΩ); then judge noise.
- [ ] Artifact check: tube occluded / probe disconnected from ear, electrodes on.
- [ ] Check wave I/V latencies against norms (after AD + acoustic delays applied).
- [ ] Confirm artifact-rejection threshold/units behave sensibly on real EEG.

### DPOAE
- [ ] Run `dpoae_timing_check` on real ear data.
- [ ] Update discrete (non-swept) branch to use new ear-cal path.
- [ ] Fully review `dpoae_validate_params` and `dpoae_online_analysis`.
- [ ] Decide "Session" ear-cal default behavior (currently prompts).
- [ ] **(confirm)** `dpoae_run` 5th argument named `ear_cal` vs `dpoae_gui` passing `transducer_cal` — likely superseded by `dpoae_earcal_context`.

### Ear calibration
- [ ] Compare against legacy method, same ear and insertion.
- [ ] Investigate "too many frequency points": click/FFT length vs resolution, `zsmo` smoothing grid, filter fitting noise between points. Overlay legacy vs new impedance/absorbance.
- [ ] Repeatability: 3–5 reinsertions, check spread.
- [ ] Cross-check against tone-sweep SPL.

## Tier 3 — Remaining measures

- [ ] **EFR** — was broken: `efr_run.m` / `efr_validate_params.m` missing; `efr_gui` loaded ABR defaults on reset. ~75% ABR; use three-stage stimulus pipeline.
- [ ] **MEMR** — files exist but predate calibration/config changes. Review gain-field split, analog level convention, ear-cal integration, elicitor ear-to-driver mapping.
- [ ] **SFOAE** — not started (launcher button disabled).
- [ ] **TEOAE** (optional) — would share spectral panel.
- [ ] Each: stub test first, then hardware.
- [ ] **(confirm)** Decide on shared GUI panels (evoked / spectral / sweep) from refactor plan before adding MEMR/SFOAE.

## Tier 4 — Infrastructure & housekeeping

- [ ] Fix launcher color-indexing bug; enable FPL calibration button.
- [ ] Calibration-only launch path from session-selection screen.
- [ ] Log completed probe/ear calibrations in session record (lean yes — traceability).
- [ ] **(confirm)** `TestMeasureContract.m`; `measure_slug` field to resolve `earcal_make_file_tag` naming inconsistency.

---

## Minimum before real subjects

1. Tier 1 complete.
2. ABR and DPOAE validated on self with good SNR.
3. Ear-cal comparison against legacy done.

EFR/MEMR/SFOAE can follow without invalidating collected data, as long as the calibration chain is locked down and logged.
