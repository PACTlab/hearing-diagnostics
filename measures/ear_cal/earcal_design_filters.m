function ec = earcal_design_filters(ec, params)
% EARCAL_DESIGN_FILTERS  Correction filter for each driver of a click ear cal.
%
% Flattens the ear's level response (FPL or SPL, whichever ec.target says)
% across params.band_hz. Adds ec.filter, a [1 x ndrv] struct array, so the
% filter is saved with the cal and cannot drift from the data it came from.
%
% How the filter is built:
%   1. Take the level at the reference, L(f), on bins with enough SNR.
%   2. Smooth it over params.filter_smooth_oct on a log-frequency grid, so
%      narrow standing-wave notches are not inverted.
%   3. gain(f) = L_ref - L(f), where L_ref is the median smoothed level.
%      Boost is limited to filter_max_boost_db, cut to filter_max_cut_db.
%   4. Outside the band, the edge gain is held.
%   5. Minimum phase (default): cepstral method, so there is no pre-ringing
%      and almost no delay. Linear phase: windowed inverse FFT.
%
% Level bookkeeping, for cal_apply_stimulus:
%   A tone at f through the filter, starting at digital peak ref_peak,
%   comes out at L(f) + gain(f) = ref_level_db (dB) at 0 dB attenuation.
%   cal_apply_stimulus renormalizes the filtered waveform back to
%   ref_peak, so for broadband stimuli it must account for that scale.
%
% Inputs:
%   ec     - from earcal_compute
%   params - from earcal_default_params (the filter_* fields)
%
% Output: ec with .filter(d), one per driver, fields:
%   .driver, .target, .usable, .ok, .flags
%   .b                  [order+1 x 1] FIR coefficients (1 if not usable)
%   .phase, .order, .fs
%   .ref_level_db       L_ref
%   .eq_delay_samples   energy-centroid delay, same measure cal_apply_stimulus uses
%   .n_bins_used, .clipped_frac
%   .trunc_err_p95_db   how far the FIR is from the designed gain (95th pct)
%   .pred_level_db      [nf x 1] level after the filter on the bins used
%   .pred_resid_std_db, .pred_resid_max_db   deviation of that from L_ref
%   .gain_max_db
%   .smooth_oct, .max_boost_db, .max_cut_db

target = upper(char(ec.target));
switch target
    case 'FPL'
        L = ec.fpl_at_ref_db;
    case 'SPL'
        L = ec.spl_at_ref_db;
    otherwise
        error('earcal_design_filters:badTarget', 'ec.target must be FPL or SPL.');
end

fs    = ec.conditions.fs;
n_drv = numel(ec.drivers);

for d = 1:n_drv
    good = ec.valid(:, d) & ec.snr_bin_db(:, d) >= params.filter_min_bin_snr_db;
    filt = designOne(ec.freq, L(:, d), good, fs, params);
    filt.driver = ec.drivers(d);
    filt.target = target;
    if ~ec.pass(d)
        filt.flags{end+1} = 'driver did not pass its ear cal checks';
        filt.ok = false;
    end
    all_filt(d) = filt; %#ok<AGROW>
end

ec.filter = all_filt;

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function filt = designOne(freq, L, good, fs, params)

filt = emptyFilter(params, fs);

f    = freq(:);
L    = L(:);
band = f >= params.band_hz(1) & f <= params.band_hz(2);
use  = band & good(:) & isfinite(L);

filt.n_bins_used = nnz(use);
if nnz(use) < 10
    filt.flags{end+1} = sprintf('only %d usable bins in band; no filter designed', nnz(use));
    return
end

fl = f(use);
Ll = L(use);

%% --- Smooth on a log-frequency grid ---

n_grid = 512;
fgrid  = logspace(log10(fl(1)), log10(fl(end)), n_grid)';
% Rounding in log10/10^x can put the end points just outside [fl(1) fl(end)],
% which makes interp1 return NaN there and poisons the smoothing and median.
fgrid(1)   = fl(1);
fgrid(end) = fl(end);
Lg     = interp1(fl, Ll, fgrid, 'linear');
if any(~isfinite(Lg))
    error('earcal_design_filters:nonFinite', ...
        'Interpolated level contains NaN/Inf; cannot design a filter.');
end

step_oct = log2(fgrid(end) / fgrid(1)) / (n_grid - 1);
w = round(params.filter_smooth_oct / step_oct);
if w > 1
    Ls = movmean(Lg, w, 'Endpoints', 'shrink');
else
    Ls = Lg;
end

%% --- Gain, limited ---

L_ref = median(Ls);
g     = L_ref - Ls;
if ~isfinite(L_ref) || any(~isfinite(g))
    error('earcal_design_filters:nonFinite', ...
        'Filter gain contains NaN/Inf (L_ref = %g). Not designing from it.', L_ref);
end

filt.clipped_frac = mean(g > params.filter_max_boost_db | g < -params.filter_max_cut_db);
g = min(max(g, -params.filter_max_cut_db), params.filter_max_boost_db);

%% --- Dense grid; edge gain held outside the band ---

nfft = params.filter_nfft;
fd   = (0:nfft/2)' * fs / nfft;
fq   = min(max(fd, fgrid(1)), fgrid(end));
gd   = interp1(fgrid, g, fq, 'linear');
M    = 10 .^ (gd / 20);
Mful = [M; M(end-1:-1:2)];

%% --- FIR ---

N = params.filter_order;

switch lower(params.filter_phase)
    case 'min'
        c  = real(ifft(log(Mful)));
        cm = zeros(nfft, 1);
        cm(1)          = c(1);
        cm(2:nfft/2)   = 2 * c(2:nfft/2);
        cm(nfft/2 + 1) = c(nfft/2 + 1);
        h = real(ifft(exp(fft(cm))));
        b = h(1:N+1);
        q = round(0.25 * (N + 1));                     % taper the tail to zero
        b(end-q+1:end) = b(end-q+1:end) .* (0.5 * (1 + cos(pi * (1:q)' / q)));

    case 'linear'
        if mod(N, 2) == 1
            N = N + 1;
        end
        h = circshift(real(ifft(Mful)), N/2);
        b = h(1:N+1) .* (0.5 - 0.5 * cos(2 * pi * (0:N)' / N));

    otherwise
        error('earcal_design_filters:badPhase', ...
            'params.filter_phase must be ''min'' or ''linear'' (got ''%s'').', params.filter_phase);
end
b = b(:);

%% --- What the FIR actually does ---

Hdb = 20 * log10(abs(fft(b, nfft)) + eps);
Hdb = Hdb(1:nfft/2 + 1);
inb = fd >= fgrid(1) & fd <= fgrid(end);

err = sort(abs(Hdb(inb) - 20*log10(M(inb))));
filt.trunc_err_p95_db = err(max(1, ceil(0.95 * numel(err))));
filt.gain_max_db      = max(Hdb(inb));

pred = NaN(numel(f), 1);
pred(use) = Ll + interp1(fd, Hdb, fl, 'linear');
resid = pred(use) - L_ref;

e = b .^ 2;

filt.b                 = b;
filt.order             = N;
filt.ref_level_db      = L_ref;
filt.eq_delay_samples  = round(sum((0:numel(b)-1)' .* e) / sum(e));
filt.pred_level_db     = pred;
filt.pred_resid_std_db = std(resid);
filt.pred_resid_max_db = max(abs(resid));
filt.usable            = true;

%% --- Flags ---

if filt.clipped_frac > 0.10
    filt.flags{end+1} = sprintf( ...
        '%.0f%% of the band hits the boost/cut limit (+%g / -%g dB); response will not be flat there', ...
        100 * filt.clipped_frac, params.filter_max_boost_db, params.filter_max_cut_db);
end
if filt.trunc_err_p95_db > 1
    filt.flags{end+1} = sprintf( ...
        'FIR departs from the design by %.1f dB (95th pct); raise filter_order', ...
        filt.trunc_err_p95_db);
end
if filt.pred_resid_std_db > 3
    filt.flags{end+1} = sprintf( ...
        'predicted response after filtering varies by %.1f dB (std)', filt.pred_resid_std_db);
end

filt.ok = isempty(filt.flags);

end

function filt = emptyFilter(params, fs)
filt.driver            = NaN;
filt.target            = '';
filt.usable            = false;
filt.ok                = false;
filt.b                 = 1;
filt.phase             = lower(params.filter_phase);
filt.order             = params.filter_order;
filt.fs                = fs;
filt.ref_level_db      = NaN;
filt.smooth_oct        = params.filter_smooth_oct;
filt.max_boost_db      = params.filter_max_boost_db;
filt.max_cut_db        = params.filter_max_cut_db;
filt.n_bins_used       = 0;
filt.clipped_frac      = NaN;
filt.eq_delay_samples  = 0;
filt.trunc_err_p95_db  = NaN;
filt.pred_resid_std_db = NaN;
filt.pred_resid_max_db = NaN;
filt.gain_max_db       = NaN;
filt.pred_level_db     = [];
filt.flags             = {};
end
