function meas = earcal_measure_click(cfg, params, tdt, fit, stub_source)
% EARCAL_MEASURE_CLICK  Click response in the ear, one driver at a time.
%
% Measures the ear-canal pressure response Pec with the probe in the ear,
% using exactly the click the probe calibration used. The click settings
% (buffer size, onset, length, filtering, delay compensation) are read
% from fit.conditions rather than from params, so the ear measurement
% cannot drift from the Thevenin source it is later combined with.
%
% Inputs:
%   cfg         - struct from config_load
%   params      - struct from earcal_default_params
%   tdt         - struct from tdt_init, or [] for stub mode
%   fit         - probe cal fit (from probecal_fit, or the fit inside the
%                 cal returned by probecal_lookup)
%   stub_source - stub only, optional. Struct with .Zs and .Ps, each
%                 [nf x numel(fit.drivers)]: the TRUE source used to
%                 synthesize the ear recording. Default fit.Zs / fit.Ps.
%
% Output meas:
%   .freq        [nf x 1] Hz, identical to fit.freq
%   .drivers     [1 x ndrv]
%   .H           [nf x ndrv] ear-canal pressure Pec, Pa per volt of drive
%   .H_noise     [nf x ndrv] noise floor of the average, same units
%   .vavg        [N x ndrv]  averaged mic voltage at the RZ6 input
%   .snr_db, .n_good, .n_total, .peak_in_v   [1 x ndrv]
%   .driver_ok   [1 x ndrv] false if the driver produced no usable average
%   .timing      {1 x ndrv}
%   .conditions  everything the response depends on
%   .flags, .ok
%   .stub_truth  stub only: .Zec [nf x 1], .Pec [nf x ndrv], .Zs, .Ps,
%                .length_cm, .reflection, .leak_rel
%
% Units match probecal_measure_cavity: volts at the DAC output, including
% cfg.hardware.mat2volts and the analog attenuation.

if nargin < 5
    stub_source = [];
end

%% --- Validate ---

stub = isempty(tdt);
if stub && ~params.stub_mode
    error('earcal_measure_click:noHardware', ...
        ['No TDT connection and stub_mode is off. Refusing to produce ' ...
         'an ear calibration without hardware.']);
end

c_fit  = fit.conditions;
params = resolveFromProbeCal(params, c_fit);   % [] settings = same as the probe cal

if ~stub && c_fit.stub
    error('earcal_measure_click:stubProbeCal', ...
        'The probe calibration is a stub. Run a real probe cal before a real ear cal.');
end

if stub
    fs       = cfg.hardware.fs_record_hz;
    ad_delay = NaN;
else
    fs       = tdt.fs;
    ad_delay = tdt.ADdelay;
end

if abs(fs - c_fit.fs) > 1e-6 * c_fit.fs
    error('earcal_measure_click:fsMismatch', ...
        'Sampling rate is %.4f Hz but the probe cal was made at %.4f Hz.', fs, c_fit.fs);
end
if ~isequaln(ad_delay, c_fit.ad_delay_samples)
    error('earcal_measure_click:adDelayMismatch', ...
        'AD delay is %s samples but the probe cal recorded %s.', ...
        mat2str(ad_delay), mat2str(c_fit.ad_delay_samples));
end

ref_peak  = cfg.calibration.ref_peak;
mat2volts = cfg.hardware.mat2volts;
if ref_peak ~= c_fit.ref_peak || mat2volts ~= c_fit.mat2volts
    error('earcal_measure_click:levelRefMismatch', ...
        ['ref_peak / mat2volts are %g / %g in config but %g / %g in the ' ...
         'probe cal. Recalibrate the probe.'], ...
        ref_peak, mat2volts, c_fit.ref_peak, c_fit.mat2volts);
end
if ~strcmp(cfg.equipment.probe.id, c_fit.probe.id)
    error('earcal_measure_click:probeMismatch', ...
        'Config probe is %s but the probe cal is for %s.', ...
        cfg.equipment.probe.id, c_fit.probe.id);
end

N    = c_fit.buffer_size;
freq = (0:N/2)' * fs / N;
if numel(freq) ~= numel(fit.freq) || max(abs(freq - fit.freq(:))) > 1e-6 * fs
    error('earcal_measure_click:freqMismatch', ...
        'Frequency axis does not match the probe cal.');
end

drivers = params.drivers(:)';
[tf, col] = ismember(drivers, fit.drivers);
if ~all(tf)
    error('earcal_measure_click:driverNotCalibrated', ...
        'Driver(s) %s are not in the probe cal (which has %s).', ...
        mat2str(drivers(~tf)), mat2str(fit.drivers));
end
n_drv = numel(drivers);

%% --- Click, identical to the probe cal ---

stim = zeros(N, 1);
stim(c_fit.click_onset_samp + (0:c_fit.click_len_samp-1)) = ref_peak;

V_src = rfft(stim) * mat2volts * db2mag(-params.atten_db);

band = freq >= params.band_hz(1) & freq <= params.band_hz(2);

%% --- Stub ear ---

if stub
    d_cm = params.canal_diam_cm;
    if isempty(d_cm) || ~isfinite(d_cm) || d_cm <= 0
        error('earcal_measure_click:noCanalDiameter', ...
            'Stub mode needs params.canal_diam_cm to build the synthetic ear.');
    end
    if isempty(stub_source)
        stub_source.Zs = fit.Zs;
        stub_source.Ps = fit.Ps;
    end

    Zec_true = cavimp(freq, [params.stub_ear_length_cm, params.stub_ear_reflection], ...
        1, d_cm, params.canal_temp_c);
    Zec_true = Zec_true(:);

    if params.stub_leak_rel > 0
        Z0    = z_tube(params.canal_temp_c, d_cm);
        Zleak = Z0 * params.stub_leak_rel * (1 + 1i * freq / 2000);
        Zec_true = Zec_true .* Zleak ./ (Zec_true + Zleak);
    end

    meas.stub_truth.Zec        = Zec_true;
    meas.stub_truth.Pec        = NaN(numel(freq), n_drv);
    meas.stub_truth.Zs         = stub_source.Zs(:, col);
    meas.stub_truth.Ps         = stub_source.Ps(:, col);
    meas.stub_truth.length_cm  = params.stub_ear_length_cm;
    meas.stub_truth.reflection = params.stub_ear_reflection;
    meas.stub_truth.leak_rel   = params.stub_leak_rel;
end

%% --- Preallocate ---

nf = numel(freq);
meas.freq      = freq;
meas.drivers   = drivers;
meas.H         = zeros(nf, n_drv);
meas.H_noise   = zeros(nf, n_drv);
meas.vavg      = zeros(N, n_drv);
meas.snr_db    = NaN(1, n_drv);
meas.n_good    = zeros(1, n_drv);
meas.n_total   = zeros(1, n_drv);
meas.peak_in_v = zeros(1, n_drv);
meas.driver_ok = false(1, n_drv);
meas.timing    = cell(1, n_drv);
meas.flags     = {};

%% --- Measure each driver ---

for d = 1:n_drv
    drv = drivers(d);
    fprintf('Ear cal click, driver %d\n', drv);

    ch      = {zeros(N, 1), zeros(N, 1)};
    ch{drv} = stim;
    atten      = [params.silent_atten_db, params.silent_atten_db];
    atten(drv) = params.atten_db;

    if stub
        [data, timing, Pec_true] = stubRecord(cfg, params, drv, V_src, ...
            stub_source.Zs(:, col(d)), stub_source.Ps(:, col(d)), Zec_true);
        meas.stub_truth.Pec(:, d) = Pec_true;
    else
        [data, timing] = tdt_play_record(tdt, ch{1}, ch{2}, ...
            atten(1), atten(2), params.n_averages, params.n_throwaway, ...
            c_fit.delay_comp);
    end

    meas.timing{d}    = timing;
    meas.peak_in_v(d) = max(abs(data(:)));

    % --- Filter, demean, reject: same steps as the probe cal ---
    if c_fit.do_filt
        [b, a] = butter(4, c_fit.hp_cutoff_hz / (fs/2), 'high');
        data = filtfilt(b, a, data')';
    end
    data = demean(data, 2);

    energy = sum(data.^2, 2);
    thresh = median(energy) + params.reject_k * mad(energy, params.reject_mad_type);
    good   = data(energy < thresh, :);

    ng = size(good, 1);
    meas.n_good(d)  = ng;
    meas.n_total(d) = size(data, 1);

    if ng < 2
        meas.flags{end+1} = sprintf('Driver %d: only %d reps survived rejection.', drv, ng);
        continue
    end

    vavg   = mean(good, 1)';
    ne     = 2 * floor(ng/2);
    signs  = repmat([1; -1], ne/2, 1);
    vnoise = mean(good(1:ne, :) .* signs, 1)';

    meas.vavg(:, d)    = vavg;
    meas.H(:, d)       = rfft(mic_volts_to_pa(vavg,   cfg, params.mic_gain_dial)) ./ V_src;
    meas.H_noise(:, d) = rfft(mic_volts_to_pa(vnoise, cfg, params.mic_gain_dial)) ./ V_src;

    meas.snr_db(d) = median(20*log10(abs(meas.H(band, d)) ./ abs(meas.H_noise(band, d))));

    if any(~isfinite(meas.H(:, d)))
        meas.flags{end+1} = sprintf('Driver %d: response contains NaN or Inf.', drv);
        continue
    end

    meas.driver_ok(d) = true;
end

meas.ok = isempty(meas.flags);

%% --- Conditions ---

[~, gain_db] = mic_volts_to_pa(0, cfg, params.mic_gain_dial);

c.stub              = stub;
c.ear               = params.ear;
c.fs                = fs;
c.buffer_size       = N;
c.drivers           = drivers;
c.atten_db          = params.atten_db;
c.silent_atten_db   = params.silent_atten_db;
c.ref_peak          = ref_peak;
c.mat2volts         = mat2volts;
c.click_onset_samp  = c_fit.click_onset_samp;
c.click_len_samp    = c_fit.click_len_samp;
c.n_averages        = params.n_averages;
c.n_throwaway       = params.n_throwaway;
c.delay_comp        = c_fit.delay_comp;
c.ad_delay_samples  = ad_delay;
c.do_filt           = c_fit.do_filt;
c.hp_cutoff_hz      = c_fit.hp_cutoff_hz;
c.reject_k          = params.reject_k;
c.reject_mad_type   = params.reject_mad_type;
c.probe             = cfg.equipment.probe;
c.mic_gain_dial     = params.mic_gain_dial;
c.mic_total_gain_db = gain_db;
c.measured_at       = datetime('now');

meas.conditions = c;

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function [data, timing, Pec] = stubRecord(cfg, params, drv, V_src, Zs, Ps, Zec)
% Known source driving a known ear, run backwards through the mic
% conversion so the real processing path is exercised.

Pec = Ps .* Zec ./ (Zs + Zec);   % Pa per volt; NaN at DC (closed tube)
Hp  = Pec;
Hp(1) = 0;
Hp(~isfinite(Hp)) = 0;

p_true   = irfft(Hp .* V_src);
pa_per_v = mic_volts_to_pa(1, cfg, params.mic_gain_dial);
v_true   = p_true / pa_per_v;

rs = RandStream('mt19937ar', 'Seed', 5000 + drv);
n  = params.n_averages;
N  = numel(v_true);

data = repmat(v_true(:)', n, 1) + params.stub_noise_v * randn(rs, n, N);

n_art = max(1, round(0.02 * n));
idx   = randperm(rs, n, n_art);
data(idx, :) = data(idx, :) + 20 * params.stub_noise_v * randn(rs, n_art, N);

timing = struct('write_s', 0, 'settle_s', 0, 'play_s', 0, 'read_s', 0, ...
                'total_s', 0, 'stub', true);
end

function params = resolveFromProbeCal(params, c)
% Settings left empty in params are taken from the probe cal, as the old
% ear cal script did (calib.Attenuation, calib.Averages, calib.ThrowAway).
names = {'atten_db', 'silent_atten_db', 'mic_gain_dial', ...
         'n_averages', 'n_throwaway', 'reject_k'};
for k = 1:numel(names)
    n = names{k};
    if ~isfield(params, n) || isempty(params.(n))
        params.(n) = c.(n);
    end
end
if ~isfield(params, 'reject_mad_type') || isempty(params.reject_mad_type)
    params.reject_mad_type = 1;
end
end
