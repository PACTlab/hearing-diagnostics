function params = earcal_default_params()
% EARCAL_DEFAULT_PARAMS  Defaults for the in-ear calibration.
%
% The click ear cal measures the ear-canal pressure Pec with the probe in
% the ear and combines it with the probe's Thevenin source (Zs, Ps) to get
% the ear's impedance, absorbance, FPL and SPL. Both FPL and SPL are
% always computed and saved. params.target only sets which one the
% correction filter is designed against and which one the session uses
% by default.
%
% The click itself (buffer size, onset, length, filtering, delay
% compensation) is NOT set here. It is read from the probe calibration
% being used, so the ear is measured exactly the way the source was. A
% different buffer or delay setting would rotate Pec relative to Ps and
% corrupt Zec with no visible error.
%
% Attenuation, averages, throwaway reps, mic dial and the rejection
% threshold are also taken from the probe cal when left EMPTY ([]) below,
% as the old ear cal script did (calib.Attenuation, calib.Averages, ...).
% Set a value to override it.
%
% Everything here is used only by the ear cal. Shared values (mic
% sensitivity, amp gain, ref_peak, mat2volts) come from config.

%% --- Identity ---
params.measure_type = 'EARCAL';
params.ear          = 'Right';   % which ear the probe is in
params.drivers      = [1, 2];    % probe drivers -> RZ6 outputs A, B
params.target       = 'FPL';     % 'FPL' or 'SPL'
params.stub_mode    = false;

%% --- Click measurement ---
% [] = same as the probe cal.
params.atten_db        = [];
params.silent_atten_db = [];
params.mic_gain_dial   = [];
params.n_averages      = [];
params.n_throwaway     = [];
params.reject_k        = [];

% Rep rejection: keep reps with energy < median + k * mad(energy, type).
% 1 = median absolute deviation, as in the old ear cal script.
% (The probe cal uses 0, mean absolute deviation, as in the old probe script.)
params.reject_mad_type = 1;

%% --- Ear canal (for the characteristic impedance Z0) ---
% FPL needs Z0 = rho*c / (pi r^2), so it needs a canal diameter. FPL is
% only weakly sensitive to it, but it must be stated rather than guessed,
% and it is saved with every cal. The old script used the probe cal's
% cavity diameter. The GUI prefills that unless the species table below
% has an entry. Empty here means "not set": the compute step refuses to run.
params.canal_diam_cm = [];
params.canal_temp_c  = 35;      % air in an occluded canal, near body temperature

% Keys are lower-case species names as stored in metadata.species, e.g.
%   params.canal_diam_cm_by_species.chinchilla = <value>;
params.canal_diam_cm_by_species = struct();

%% --- Analysis band and checks ---
params.band_hz               = [200 20000];  % where FPL/SPL are reported and checked
params.min_snr_db            = 20;           % median over band_hz

% Leak checks, as in the old script (Groon et al.):
%   low-frequency absorbance > 0.29, or
%   low-frequency admittance phase < 44 deg (impedance phase > -44 deg).
params.leak_band_hz           = [200 500];
params.leak_phase_deg         = -44;
params.leak_max_absorbance_lf = 0.29;

% Additional checks, not in the old script:
params.max_reflectance       = 1.05;         % |R| above this is non-physical
params.max_nonpassive_frac   = 0.05;         % allowed fraction of band bins above it
params.min_source_contrast   = 0.05;         % |Ps - Pec| / |Ps| below this: Zec ill-conditioned
params.max_low_contrast_frac = 0.10;         % allowed fraction of band bins below it

%% --- Impedance estimate ---
% z0_method 'surge': refine Z0 from the data, as the old script's
%   decompose/surge did. canal_diam_cm then only seeds the search.
% z0_method 'tube': fixed Z0 from canal_diam_cm and canal_temp_c.
params.z0_method = 'surge';
params.surge_fdw = 0.55;    % bandwidth / Nyquist, as in the old script

% Smooth Zec with zsmo, which restricts the reflectance's time response
% to -0.5..2 ms. The old script had this commented out. Raw values are
% always kept (Zec_raw, R_raw) and FPL is always computed from unsmoothed data.
params.zec_smooth = true;

%% --- Correction filter ---
% Designed from the click cal's level at the reference (FPL or SPL, per
% params.target) and used for broadband stimuli (clicks, chirps). Tones
% do not need it: they get their level correction from the attenuation
% table alone, with no filter and no delay.
params.filter_phase          = 'min';   % 'min' or 'linear'. Linear adds order/2 samples of delay
params.filter_order          = 255;     % FIR order (linear phase rounds up to even)
params.filter_nfft           = 2^15;    % design grid
params.filter_smooth_oct     = 1/6;     % smoothing before inversion, octaves. 0 = none.
                                        % Keeps the filter from chasing narrow notches.
params.filter_max_boost_db   = 20;
params.filter_max_cut_db     = 30;
params.filter_min_bin_snr_db = 10;      % bins below this are interpolated across

%% --- Stub mode ---
% Synthetic ear: a closed tube of the canal diameter, same model as the
% probe cal's stub cavities. stub_leak_rel > 0 adds a leak in parallel
% (used by the test to check that the leak flag fires).
params.stub_noise_v        = 0.001;
params.stub_ear_length_cm  = 1.0;
params.stub_ear_reflection = 1;
params.stub_leak_rel       = 0;

end
