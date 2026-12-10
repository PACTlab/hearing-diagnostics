function [stim, cal_out] = cal_apply_stimulus(base_stim, params, cal_ctx)
% CAL_APPLY_STIMULUS  Shared calibration and level control for all measures.
%
% Single entry point for ABR, EFR, DPOAE, SFOAE and anything added later.
% Takes a peak-normalized, level-independent stimulus and returns the
% waveform to play plus the ANALOG ATTENUATION for each requested level.
%
% Inputs:
%   base_stim - [n x 1] stimulus, peak normalized to ref_peak.
%               Must NOT have level scaling applied.
%   params    - measure params. Uses:
%                 .cal_type       'atten' | 'none' | 'allstop' | 'SPL' | 'FPL'
%                 .levels_dbspl   level list; meaning depends on cal_type
%                 .apply_ear_cal  filter broadband stimuli with the ear cal
%                 .stim_type      optional; 'toneburst' is never filtered
%   cal_ctx   - optional struct; any field may be omitted:
%                 .transducer_cal  from cal_load_transducer, or []
%                 .ear_cal         from earcal_context, or [] (see below)
%                 .inst_freq_hz    swept stimuli: instantaneous frequency of
%                                  every sample, Hz (see CONSTANT-LEVEL SWEEPS)
%                 .sweep_cal       'amplitude' (default) | 'filter': how a sweep is
%                                  made constant-level
%                 .sweep_smooth_oct  smoothing of the level curve, default 1/6
%                 .fpl_cal         Thevenin source, or []
%
% cal_ctx.ear_cal (built by earcal_context):
%   .ec             the click ear cal (earcal_compute + earcal_design_filters)
%   .col            column of ec for the driver being played
%   .b              correction filter, or [] if the cal has none
%   .eq_delay_samples, .source_file, .target, .driver, .measured_at
%   .filter_target  'FPL' or 'SPL', what the filter flattens
%   .warnings       cellstr carried into cal_out.warnings
%
% Outputs:
%   stim    - [n x 1] waveform to load into the play buffer
%   cal_out - provenance and attenuation, saved with the run:
%               .atten_db          [1 x n_levels] -> att_ch1 / att_ch2
%               .levels_requested  [1 x n_levels] as given
%               .levels_achieved   [1 x n_levels] after clamp + quantize,
%                                  in level_units (for FPL/SPL, the level
%                                  actually presented, not the attenuation)
%               .level_units       'dB attenuation' | 'dB peSPL' | 'dB peFPL'
%               .level_at_0db      FPL/SPL: level of this stimulus at 0 dB
%                                  attenuation, i.e. the loudest reachable
%               .level_basis       how the level was defined
%               .sweep             swept stimuli: f range, level range, the
%                                  digital gain applied, smoothing residual
%               .clamped           [1 x n_levels] logical
%               .digital_peak      scalar peak actually used
%               .cal_type          char
%               .eq_applied        logical, the filter was applied
%               .eq_delay_samples  filter delay, to add to the AD delay
%               .eq_scale          renormalization applied after filtering
%               .ear_cal_applied   logical
%               .ear_cal_file      char
%               .transducer_file   char
%               .measured_through  char
%               .gated             logical (allstop)
%               .warnings          cellstr
%
% CAL TYPES
%   'atten'   levels_dbspl is POSITIVE ATTENUATION in dB, 0 = loudest.
%             Needs no calibration file.
%   'none'    No attenuation, level list ignored. Hardware debugging only.
%   'allstop' Digital zeros AND maximum analog attenuation, so a control
%             run is genuinely silent rather than merely quiet.
%   'FPL'     levels_dbspl is dB PEAK-EQUIVALENT forward pressure level.
%   'SPL'     levels_dbspl is dB peak-equivalent SPL at the probe mic.
%
% CONSTANT-LEVEL SWEEPS (FPL and SPL)
%   A swept tone cannot be given one peak-equivalent level: the ear's
%   response changes by tens of dB across the sweep. If cal_ctx.inst_freq_hz
%   (the instantaneous frequency of every sample, in Hz) is supplied, the
%   level is instead made constant over the sweep, by one of two methods
%   chosen with cal_ctx.sweep_cal:
%
%   'amplitude' (default here)  The digital amplitude is shaped over time:
%       g(t) = 10^((L_sweep - L_ref(f(t))) / 20)
%       where L_ref(f) is the ear cal's level at 0 dB attenuation for a
%       sinusoid at digital peak ref_peak, smoothed over 1/6 octave, and
%       L_sweep is its lowest value on the sweep. Exact on the smoothed
%       curve, no gain limits, and the phase of the sweep is untouched.
%
%   'filter'  The ear cal's correction filter is applied to the sweep (the
%       same filter used for clicks), then the waveform is renormalized to
%       ref_peak. The level at each instant is predicted from the filter's
%       gain at that instant's frequency. The filter is limited in boost
%       and cut and in resolution, so the result is only as flat as the
%       filter makes it; cal_out.sweep.corrected_* report how flat. The
%       length of the stimulus is kept (the filter tail is not appended),
%       so both channels stay the same length.
%
%   In both cases atten = L_sweep - requested, where L_sweep is the level
%   at 0 dB attenuation (amplitude: the lowest level on the sweep; filter:
%   the median level after filtering). A constant-frequency tone works
%   through the same call (inst_freq_hz constant).
%
% PEAK-EQUIVALENT LEVEL (FPL and SPL)
%   The stimulus actually being played (after any filtering and
%   renormalization to ref_peak) is passed through the ear cal's complex
%   Pfor (FPL) or Pec (SPL), in Pa per volt at the DAC output. The peak of
%   the resulting pressure waveform, expressed as the rms level of a
%   sinusoid with that same peak, is the level at 0 dB attenuation. The
%   attenuation for a requested level is then
%       atten = level_at_0db - requested
%   This holds for tones, filtered clicks and anything else, and it
%   includes the filter's gain and the renormalization automatically.

if nargin < 3 || isempty(cal_ctx)
    cal_ctx = struct();
end

cfg = config_load();

max_atten_db  = cfg.hardware.max_atten_db;
atten_step_db = cfg.hardware.atten_step_db;
ref_peak      = cfg.calibration.ref_peak;
mat2volts     = cfg.hardware.mat2volts;

cal_type = lower(params.cal_type);

%% --- Initialize output ---

cal_out = struct( ...
    'atten_db',         [], ...
    'levels_requested', params.levels_dbspl(:)', ...
    'levels_achieved',  [], ...
    'level_units',      '', ...
    'level_at_0db',     NaN, ...
    'level_basis',      '', ...
    'sweep',            [], ...
    'clamped',          [], ...
    'digital_peak',     NaN, ...
    'cal_type',         params.cal_type, ...
    'eq_applied',       false, ...
    'eq_delay_samples', 0, ...
    'eq_scale',         1, ...
    'ear_cal_applied',  false, ...
    'ear_cal_file',     '', ...
    'ear_cal_target',   '', ...
    'ear_cal_driver',   NaN, ...
    'ear_cal_measured_at', '', ...
    'transducer_file',  '', ...
    'measured_through', cfg.calibration.measured_through, ...
    'gated',            false, ...
    'warnings',         {{}});

stim      = base_stim(:);
n_levels  = numel(params.levels_dbspl);

%% --- Ear cal context ---

ear_cal = [];
if isfield(cal_ctx, 'ear_cal') && ~isempty(cal_ctx.ear_cal)
    ear_cal = cal_ctx.ear_cal;
    if isfield(ear_cal, 'source_file')
        cal_out.ear_cal_file = ear_cal.source_file;
    end
    if isfield(ear_cal, 'target')
        cal_out.ear_cal_target = ear_cal.target;
    end
    if isfield(ear_cal, 'driver')
        cal_out.ear_cal_driver = ear_cal.driver;
    end
    if isfield(ear_cal, 'measured_at')
        cal_out.ear_cal_measured_at = char(ear_cal.measured_at, 'yyyy-MM-dd HH:mm:ss');
    end
    if isfield(ear_cal, 'warnings')
        cal_out.warnings = [cal_out.warnings, ear_cal.warnings(:)'];
    end
end

%% --- Swept / instantaneous-frequency stimulus ---

inst_f = [];
if isfield(cal_ctx, 'inst_freq_hz') && ~isempty(cal_ctx.inst_freq_hz)
    inst_f = cal_ctx.inst_freq_hz(:);
end
is_sweep = ~isempty(inst_f);

sweep_mode = 'amplitude';
if isfield(cal_ctx, 'sweep_cal') && ~isempty(cal_ctx.sweep_cal)
    sweep_mode = lower(char(cal_ctx.sweep_cal));
    if ~ismember(sweep_mode, {'amplitude', 'filter'})
        error('cal_apply_stimulus:badSweepCal', ...
            'sweep_cal must be ''amplitude'' or ''filter'' (got ''%s'').', sweep_mode);
    end
end

sweep_smooth_oct = 1/6;
if isfield(cal_ctx, 'sweep_smooth_oct') && ~isempty(cal_ctx.sweep_smooth_oct)
    sweep_smooth_oct = cal_ctx.sweep_smooth_oct;
end

%% --- Check the input really is peak-normalized ---
% Level scaling applied upstream would compound with the analog
% attenuation and put every level wrong by an unknown amount.

observed_peak = max(abs(stim));

if observed_peak == 0
    cal_out.warnings{end+1} = 'Input stimulus is all zeros.';
elseif abs(observed_peak - ref_peak) > 0.02
    cal_out.warnings{end+1} = sprintf( ...
        ['Stimulus peak is %.4f but ref_peak is %.4f. Normalize in ' ...
         '{m}_make_stimulus; do not apply level scaling there.'], ...
        observed_peak, ref_peak);
    warning('cal_apply_stimulus:notNormalized', '%s', cal_out.warnings{end});
end

cal_out.digital_peak = observed_peak;

%% =================================================================
%  SPECTRAL CORRECTION
%% =================================================================
% Independent of the level reference below, and done first, because for
% FPL and SPL the level is computed from the waveform that is finally played.
%
% Applied to the UNPADDED waveform, because an FIR filter's group delay
% would otherwise shift stimulus onset relative to rec_window_ms.
%
% Tone bursts are never filtered: their level comes straight from the ear
% cal, and a filter would only add delay and change the burst's shape.

want_filter = isfield(params, 'apply_ear_cal') && params.apply_ear_cal;
is_tone     = isfield(params, 'stim_type') && strcmpi(params.stim_type, 'toneburst');

if want_filter && is_tone
    cal_out.warnings{end+1} = ...
        'apply_ear_cal does not apply to tone bursts; they are not filtered.';
    want_filter = false;
end
if is_sweep
    % For a sweep the calibration method decides, not apply_ear_cal.
    if strcmp(sweep_mode, 'filter')
        want_filter = true;
    else
        if want_filter
            cal_out.warnings{end+1} = ...
                ['apply_ear_cal does not apply to swept stimuli in amplitude ' ...
                 'mode; their level is held constant by shaping the amplitude.'];
        end
        want_filter = false;
    end
end

if want_filter
    b = [];
    if ~isempty(ear_cal) && isfield(ear_cal, 'b')
        b = ear_cal.b(:);
    end

    if isempty(ear_cal)
        cal_out.warnings{end+1} = ...
            ['apply_ear_cal is true but no in-ear cal is loaded. ' ...
             'Running uncorrected.'];
        warning('cal_apply:noInearCal', '%s', cal_out.warnings{end});
    elseif isempty(b)
        cal_out.warnings{end+1} = ...
            'This ear cal has no usable correction filter. Running unfiltered.';
        warning('cal_apply:noFilter', '%s', cal_out.warnings{end});
    else
        % Keep the filter's tail. Filtering the bare waveform and cutting
        % at its original length would throw the ringing away.
        if is_sweep
            % A sweep keeps its length, so the two primaries stay the same
            % length. Its ends are ramped, so little is lost.
            y = filter(b, 1, stim);
        else
            y    = filter(b, 1, [stim; zeros(numel(b) - 1, 1)]);
            last = find(abs(y) > 1e-3 * max(abs(y)), 1, 'last');   % -60 dB
            y    = y(1:max(last, numel(stim)));
        end

        % Filtering changes the peak. Renormalize so the digital amplitude
        % stays at ref_peak and the analog attenuation stays meaningful.
        new_peak = max(abs(y));
        scale    = 1;
        if new_peak > 0
            scale = ref_peak / new_peak;
        end
        stim = y * scale;

        cal_out.eq_applied       = true;
        cal_out.ear_cal_applied  = true;
        cal_out.eq_scale         = scale;
        cal_out.digital_peak     = max(abs(stim));
        if isfield(ear_cal, 'eq_delay_samples')
            cal_out.eq_delay_samples = ear_cal.eq_delay_samples;
        else
            cal_out.eq_delay_samples = firGroupDelay(b);
        end

        if isfield(ear_cal, 'filter_target') && ...
                ismember(cal_type, {'fpl', 'spl'}) && ...
                ~strcmpi(ear_cal.filter_target, cal_type)
            cal_out.warnings{end+1} = sprintf( ...
                ['The filter flattens %s but levels are in %s. Levels are ' ...
                 'still computed correctly; only the spectral shape follows %s.'], ...
                upper(ear_cal.filter_target), upper(cal_type), ...
                upper(ear_cal.filter_target));
        end
    end
end

if is_sweep && strcmp(sweep_mode, 'filter') && ~cal_out.eq_applied
    error('cal_apply_stimulus:noSweepFilter', ...
        ['sweep_cal ''filter'' needs a usable correction filter in the ear ' ...
         'cal, and this one has none (see its filter flags). Use ''amplitude''.']);
end

%% =================================================================
%  LEVEL REFERENCE
%% =================================================================

switch cal_type

    case 'atten'
        % levels_dbspl IS the attenuation, positive, 0 = loudest
        cal_out.level_units = 'dB attenuation';
        atten_req = params.levels_dbspl(:)';

        if any(atten_req < 0)
            error('cal_apply_stimulus:negativeAtten', ...
                ['cal_type ''atten'' takes POSITIVE attenuation values ' ...
                 'with 0 = loudest. Got a negative entry.']);
        end

    case 'none'
        cal_out.level_units = 'none (fixed output)';
        atten_req = zeros(1, n_levels);
        cal_out.warnings{end+1} = ...
            'cal_type ''none'': level list ignored, output at full scale.';

    case 'allstop'
        cal_out.level_units = 'none (gated off)';
        atten_req      = repmat(max_atten_db, 1, n_levels);
        stim(:)        = 0;
        cal_out.gated  = true;
        cal_out.warnings{end+1} = ...
            ['cal_type ''allstop'': NO STIMULUS PRESENTED. Digital zeros ' ...
             'and maximum attenuation. This is a control run.'];
        warning('cal_apply_stimulus:outputGated', '%s', cal_out.warnings{end});

    case {'spl', 'fpl'}
        if isempty(ear_cal) || ~isfield(ear_cal, 'ec') || ~isfield(ear_cal, 'col')
            error('cal_apply_stimulus:noEarCal', ...
                ['cal_type ''%s'' needs an in-ear calibration in ' ...
                 'cal_ctx.ear_cal (see earcal_context).'], upper(cal_type));
        end

        ec  = ear_cal.ec;
        col = ear_cal.col;

        if strcmp(cal_type, 'fpl')
            Pc = ec.Pfor(:, col);
            cal_out.level_units = 'dB peFPL';
            cal_out.level_basis = ['peak-equivalent forward pressure level, ' ...
                'dB re 20 uPa, from the click ear cal'];
        else
            Pc = ec.Pec(:, col);
            cal_out.level_units = 'dB peSPL';
            cal_out.level_basis = ['peak-equivalent SPL at the probe mic, ' ...
                'dB re 20 uPa, from the click ear cal'];
        end

        if is_sweep
            % Constant level at every instant of the sweep.
            if strcmp(sweep_mode, 'filter')
                [L0, sw] = sweepLevelFiltered(inst_f, ec, col, cal_type, ...
                    sweep_smooth_oct, ear_cal.b, cal_out.eq_scale);
            else
                [stim, L0, sw] = sweepCompensate(stim, inst_f, ec, col, cal_type, ...
                    sweep_smooth_oct);
            end
            cal_out.sweep         = sw;
            cal_out.digital_peak  = max(abs(stim));
            cal_out.level_units   = strrep(cal_out.level_units, 'pe', '');
            cal_out.level_basis   = sprintf( ...
                ['constant %s over the sweep (%s), dB re 20 uPa, from the click ' ...
                 'ear cal (smoothed %.3g oct)'], upper(cal_type), sweep_mode, ...
                sweep_smooth_oct);
            if strcmp(sweep_mode, 'amplitude') && -sw.gain_range_db(1) > 45
                cal_out.warnings{end+1} = sprintf( ...
                    ['The sweep needs %.0f dB of digital gain range (%.0f Hz is the ' ...
                     'least efficient frequency). Quietest parts use few DAC bits.'], ...
                    -sw.gain_range_db(1), sw.limiting_freq_hz);
            end
        else
            % Only bins the ear cal vouches for; everything else counts as zero.
            H  = zeros(size(Pc));
            ok = ec.valid(:, col) & isfinite(Pc);
            H(ok) = Pc(ok);

            L0 = peakLevelDb(stim, H, mat2volts, 8);
            if ~isfinite(L0)
                error('cal_apply_stimulus:noLevel', ...
                    ['Could not compute the stimulus level from the ear cal ' ...
                     '(no energy inside its valid band?).']);
            end
        end

        cal_out.level_at_0db = L0;
        atten_req = L0 - params.levels_dbspl(:)';

    otherwise
        error('cal_apply_stimulus:unknownCalType', ...
            ['Unknown cal_type: %s. Use atten, none, allstop, SPL, ' ...
             'or FPL.'], params.cal_type);
end

%% =================================================================
%  CLAMP AND QUANTIZE ATTENUATION
%% =================================================================
% Clamp and record, rather than error. A clamped level is still useful
% data as long as the run file says plainly what was actually presented.

atten_clamped = min(max(atten_req, 0), max_atten_db);
cal_out.clamped = atten_clamped ~= atten_req;

if any(cal_out.clamped)
    idx = find(cal_out.clamped);
    if ismember(cal_type, {'spl', 'fpl'})
        cal_out.warnings{end+1} = sprintf( ...
            ['%d of %d requested levels cannot be reached and were clamped ' ...
             '(this stimulus reaches %.1f %s at 0 dB attenuation; attenuator ' ...
             'range [0 %g] dB). Requested: %s'], ...
            numel(idx), n_levels, cal_out.level_at_0db, cal_out.level_units, ...
            max_atten_db, mat2str(params.levels_dbspl(idx)));
    else
        cal_out.warnings{end+1} = sprintf( ...
            ['%d of %d requested levels exceed the attenuator range ' ...
             '[0 %g] dB and were clamped. Requested: %s'], ...
            numel(idx), n_levels, max_atten_db, mat2str(atten_req(idx)));
    end
    warning('cal_apply_stimulus:attenClamped', '%s', cal_out.warnings{end});
end

if atten_step_db > 0
    atten_final = round(atten_clamped / atten_step_db) * atten_step_db;
else
    atten_final = atten_clamped;
end

cal_out.atten_db = atten_final;

%% --- What was actually presented ---

switch cal_type
    case {'spl', 'fpl'}
        cal_out.levels_achieved = cal_out.level_at_0db - atten_final;
    otherwise
        cal_out.levels_achieved = atten_final;
end

%% --- Transducer provenance, even when unused ---

if isfield(cal_ctx, 'transducer_cal') && ~isempty(cal_ctx.transducer_cal) ...
        && isfield(cal_ctx.transducer_cal, 'filename')
    cal_out.transducer_file = cal_ctx.transducer_cal.filename;
end

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function L0 = peakLevelDb(x, H, mat2volts, up)
% Peak-equivalent level, dB re 20 uPa rms, of stimulus x (digital, peak
% <= 1) at 0 dB attenuation, given a pressure response H in Pa per volt at
% the DAC output on the ear cal's one-sided frequency grid.
%
% The pressure waveform is built in the frequency domain and upsampled by
% 'up' before taking the peak, so the answer does not depend on where the
% samples happen to fall on a high-frequency tone.

N = 2 * (numel(H) - 1);
x = x(:);

if numel(x) > N
    error('cal_apply_stimulus:stimTooLongForCal', ...
        ['Stimulus (%d samples) is longer than the ear cal buffer (%d). ' ...
         'Use a shorter stimulus or remeasure the ear cal with a longer buffer.'], ...
        numel(x), N);
end

X = fft(x, N);
Y = X(1:N/2 + 1) .* H(:) * mat2volts;
Y(end) = 0;                                  % Nyquist bin: no defined phase

L  = up * N;
Yf = zeros(L, 1);
Yf(1:N/2 + 1)       = Y;
Yf(L - N/2 + 2:L)   = conj(Y(N/2:-1:2));

p  = real(ifft(Yf)) * up;                    % Pa, at 0 dB attenuation
pk = max(abs(p));

if pk > 0
    L0 = 20 * log10(pk / sqrt(2) / 20e-6);
else
    L0 = -Inf;
end
end

function d = firGroupDelay(b)
% Group delay of an FIR filter, in samples, as its energy centroid.
% For a linear-phase filter this is (length-1)/2; the centroid is a
% reasonable approximation for the minimum-phase case too.
b = b(:);
e = b.^2;
if sum(e) == 0
    d = 0;
    return
end
d = round(sum((0:numel(b)-1)' .* e) / sum(e));
end

function [L_inst, curve] = sweepLevelCurve(f_inst, ec, col, cal_type, smooth_oct)
% The ear's level at 0 dB attenuation (a sinusoid at digital peak ref_peak),
% smoothed over smooth_oct octaves, evaluated at every instant of the sweep.

f_inst = f_inst(:);
if any(~isfinite(f_inst)) || any(f_inst <= 0)
    error('cal_apply_stimulus:sweepFreq', 'inst_freq_hz must be finite and positive.');
end

if strcmp(cal_type, 'fpl')
    L = ec.fpl_at_ref_db(:, col);
else
    L = ec.spl_at_ref_db(:, col);
end
use = ec.valid(:, col) & isfinite(L) & ec.freq > 0;
f   = ec.freq(use);
Lv  = L(use);
if numel(f) < 10
    error('cal_apply_stimulus:sweepNoCal', ...
        'The ear cal has too few valid bins to calibrate a sweep.');
end

% Smooth in dB on a log-frequency grid, as the filter design does.
n_grid = 512;
fgrid  = logspace(log10(f(1)), log10(f(end)), n_grid)';
fgrid(1) = f(1);  fgrid(end) = f(end);
Lg     = interp1(f, Lv, fgrid, 'linear');
step   = log2(fgrid(end) / fgrid(1)) / (n_grid - 1);
w      = round(smooth_oct / step);
if w > 1
    Lg = movmean(Lg, w, 'Endpoints', 'shrink');
end

% The sweep must lie inside the calibrated band.
tol = 0.01;
if min(f_inst) < fgrid(1) * (1 - tol) || max(f_inst) > fgrid(end) * (1 + tol)
    error('cal_apply_stimulus:sweepOutsideCal', ...
        ['The sweep covers %.0f-%.0f Hz but the ear cal is valid only over ' ...
         '%.0f-%.0f Hz.'], min(f_inst), max(f_inst), fgrid(1), fgrid(end));
end
fq = min(max(f_inst, fgrid(1)), fgrid(end));

L_inst = interp1(log2(fgrid), Lg, log2(fq), 'linear');

Lu    = interp1(log2(f), Lv, log2(fq), 'linear');
resid = Lu - L_inst;
resid = resid(isfinite(resid));

curve.freq_hz       = fgrid;
curve.level_db      = Lg;
curve.smooth_oct    = smooth_oct;
curve.resid_std_db  = std(resid);
curve.resid_max_db  = max(abs(resid));
end

function [y, Lsweep, sw] = sweepCompensate(x, f_inst, ec, col, cal_type, smooth_oct)
% 'amplitude' mode: shape the digital amplitude over time so the level at
% the ear is constant.

x = x(:);
f_inst = f_inst(:);
if numel(f_inst) ~= numel(x)
    error('cal_apply_stimulus:sweepLength', ...
        'inst_freq_hz has %d samples but the stimulus has %d.', numel(f_inst), numel(x));
end

[L_inst, curve] = sweepLevelCurve(f_inst, ec, col, cal_type, smooth_oct);

Lsweep = min(L_inst);
g      = 10 .^ ((Lsweep - L_inst) / 20);
y      = x .* g;

[~, ilim] = min(L_inst);

sw = commonSweepFields('amplitude', f_inst, L_inst, curve);
sw.corrected_range_db = [Lsweep Lsweep];
sw.corrected_std_db   = 0;
sw.gain_range_db      = [20 * log10(min(g)) 0];
sw.limiting_freq_hz   = f_inst(ilim);
end

function [Lsweep, sw] = sweepLevelFiltered(f_inst, ec, col, cal_type, smooth_oct, b, scale)
% 'filter' mode: the sweep has already been filtered and renormalized.
% Predict the level at each instant from the filter's gain at that
% instant's frequency (slow sweep, so quasi-static).

f_inst = f_inst(:);
[L_inst, curve] = sweepLevelCurve(f_inst, ec, col, cal_type, smooth_oct);

fs   = ec.conditions.fs;
nfft = 2^15;
Hb   = abs(fft(b(:), nfft));
fh   = (0:nfft/2)' * fs / nfft;
G_db = 20 * log10(interp1(fh, Hb(1:nfft/2 + 1), f_inst, 'linear') + eps) + 20 * log10(scale);

Lc     = L_inst + G_db;
Lsweep = median(Lc);

[~, ilim] = min(Lc);

sw = commonSweepFields('filter', f_inst, L_inst, curve);
sw.corrected_range_db = [min(Lc) max(Lc)];
sw.corrected_std_db   = std(Lc);
sw.gain_range_db      = [min(G_db) max(G_db)];
sw.limiting_freq_hz   = f_inst(ilim);
end

function sw = commonSweepFields(mode, f_inst, L_inst, curve)
sw.mode               = mode;
sw.f_range_hz         = [min(f_inst) max(f_inst)];
sw.level_range_db     = [min(L_inst) max(L_inst)];   % the ear's own variation, uncorrected
sw.smooth_oct         = curve.smooth_oct;
sw.resid_std_db       = curve.resid_std_db;
sw.resid_max_db       = curve.resid_max_db;
sw.curve_freq_hz      = curve.freq_hz;
sw.curve_level_db     = curve.level_db;
end
