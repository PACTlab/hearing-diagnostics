function ec = earcal_compute(meas, fit, params, probe_cal_path)
% EARCAL_COMPUTE  Ear impedance, reflectance, FPL and SPL from an ear click.
%
% Combines the ear-canal pressure Pec (earcal_measure_click) with the
% probe's Thevenin source Zs, Ps (probecal_fit):
%
%   Zec  = Zs * Pec / (Ps - Pec)              ear load impedance
%   R    = (Zec - Z0) / (Zec + Z0)            pressure reflectance
%   Pfor = Pec * (Zec + Z0) / (2 * Zec)       forward pressure
%
% R and Pfor are computed in forms that never divide by Zec, so they stay
% finite where Pec approaches Ps (large Zec) or where Pec has a standing-
% wave null (Zec near zero):
%   Pfor = (Pec + Z0 * (Ps - Pec) / Zs) / 2
%   R    = (Zs*Pec - Z0*(Ps-Pec)) / (Zs*Pec + Z0*(Ps-Pec))
%
% Inputs:
%   meas           - from earcal_measure_click
%   fit            - the probe cal fit the measurement was made against
%   params         - from earcal_default_params (canal_diam_cm must be set)
%   probe_cal_path - file the fit came from, for provenance ('' if in memory)
%
% Output ec (per-driver columns, in meas.drivers order):
%   .freq, .drivers
%   .Pec, .H_noise, .Zs, .Ps, .Zec, .R, .Pfor   [nf x ndrv]
%   .Z0                 characteristic impedance of the canal (z_tube units)
%   .spl_at_ref_db      [nf x ndrv] SPL at the mic          } for a sinusoid of digital
%   .fpl_at_ref_db      [nf x ndrv] forward pressure level  } peak ref_peak at 0 dB atten
%   .snr_bin_db         [nf x ndrv]
%   .valid              [nf x ndrv] in band_hz and finite
%   .snr_db, .leak_phase_deg, .nonpassive_frac, .low_contrast_frac  [1 x ndrv]
%   .pass               [1 x ndrv]
%   .ok                 all drivers pass and the probe cal passed
%   .flags, .notes      cellstr
%   .target             'FPL' or 'SPL'
%   .level_ref          text description of the level reference
%   .conditions         measurement conditions plus probe cal provenance
%
% A tone at frequency f and attenuation A then produces
%   fpl_at_ref_db(f) - A   dB FPL   (and likewise for SPL),
% which is what cal_apply_stimulus will invert.

if nargin < 4
    probe_cal_path = '';
end

%% --- Validate ---

target = upper(char(params.target));
if ~ismember(target, {'FPL', 'SPL'})
    error('earcal_compute:badTarget', ...
        'params.target must be ''FPL'' or ''SPL'' (got ''%s'').', target);
end

d_cm = params.canal_diam_cm;
if isempty(d_cm) || ~isscalar(d_cm) || ~isfinite(d_cm) || d_cm <= 0
    error('earcal_compute:noCanalDiameter', ...
        ['params.canal_diam_cm is not set. FPL needs the ear-canal diameter ' ...
         'for Z0.\nSet it in the GUI or from params.canal_diam_cm_by_species.']);
end

cm = meas.conditions;
cf = fit.conditions;

% These change Pec relative to Ps. A mismatch corrupts Zec and FPL without
% making anything look wrong, so refuse rather than warn.
must_match = {'buffer_size', 'ref_peak', 'mat2volts', 'click_onset_samp', ...
              'click_len_samp', 'delay_comp', 'ad_delay_samples', 'do_filt'};
for k = 1:numel(must_match)
    f = must_match{k};
    if ~isequaln(cm.(f), cf.(f))
        mismatch(f, cm.(f), cf.(f));
    end
end
if cf.do_filt && ~isequal(cm.hp_cutoff_hz, cf.hp_cutoff_hz)
    mismatch('hp_cutoff_hz', cm.hp_cutoff_hz, cf.hp_cutoff_hz);
end
if abs(cm.fs - cf.fs) > 1e-6 * cf.fs
    mismatch('fs', cm.fs, cf.fs);
end
if ~strcmp(cm.probe.id, cf.probe.id)
    error('earcal_compute:probeMismatch', ...
        'Ear measured with probe %s, but the probe cal is for %s.', ...
        cm.probe.id, cf.probe.id);
end
if ~cm.stub && cf.stub
    error('earcal_compute:stubProbeCal', ...
        'A real ear measurement cannot be combined with a stub probe cal.');
end

freq    = meas.freq(:);
drivers = meas.drivers;
n_drv   = numel(drivers);
nf      = numel(freq);

if nf ~= numel(fit.freq)
    error('earcal_compute:freqMismatch', 'Frequency axis does not match the probe cal.');
end

[tf, col] = ismember(drivers, fit.drivers);
if ~all(tf)
    error('earcal_compute:driverNotCalibrated', ...
        'Driver(s) %s are not in the probe cal.', mat2str(drivers(~tf)));
end

%% --- Functions the chosen options need ---
% A missing function is a setup problem, not a data problem, so it stops
% here rather than quietly falling back to raw values.
need = {};
if params.zec_smooth
    need{end+1} = 'zsmo';
end
if strcmpi(params.z0_method, 'surge')
    need = [need, {'surge', 'fd_window'}];
end
missing = need(cellfun(@(n) exist(n) == 0, need)); %#ok<EXIST>
if ~isempty(missing)
    error('earcal_compute:missingFunction', ...
        ['These functions are not on the MATLAB path: %s.\n' ...
         'Copy them from the old ear cal code into the repo, or set ' ...
         'params.zec_smooth = false / params.z0_method = ''tube''.'], ...
        strjoin(missing, ', '));
end

%% --- Setup ---

Z0    = z_tube(params.canal_temp_c, d_cm);
scale = cm.ref_peak * cm.mat2volts / sqrt(2) / 20e-6;   % Pa/V -> rms re 20 uPa

band      = freq >= params.band_hz(1)      & freq <= params.band_hz(2);
leak_bins = freq >= params.leak_band_hz(1) & freq <= params.leak_band_hz(2);

ec.freq    = freq;
ec.drivers = drivers;
ec.Z0      = Z0;

blank = NaN(nf, n_drv);
ec.Pec = blank;  ec.H_noise = blank;  ec.Zs = blank;  ec.Ps = blank;
ec.Zec = blank;  ec.R = blank;        ec.Pfor = blank;
ec.spl_at_ref_db = blank;
ec.fpl_at_ref_db = blank;
ec.snr_bin_db    = blank;
ec.valid         = false(nf, n_drv);

ec.snr_db            = NaN(1, n_drv);
ec.leak_phase_deg    = NaN(1, n_drv);
ec.nonpassive_frac   = NaN(1, n_drv);
ec.low_contrast_frac = NaN(1, n_drv);
ec.pass              = false(1, n_drv);

ec.flags = {};
ec.notes = {};

ec.Zec_raw = blank;  ec.R_raw = blank;
ec.Z0_used = NaN(1, n_drv);          % Z0 actually used per driver
ec.zec_smoothed = false(1, n_drv);
ec.fres_khz = NaN(1, n_drv);         % first half-wave resonance
ec.absorbance_lf = NaN(1, n_drv);   % mean(1 - |R|^2) over leak_band_hz

%% --- Each driver ---

for d = 1:n_drv
    drv = drivers(d);
    dflags = {};

    Zs  = fit.Zs(:, col(d));
    Ps  = fit.Ps(:, col(d));
    Pec = meas.H(:, d);
    dP  = Ps - Pec;

    Zec_raw = Zs .* Pec ./ dP;     % same as ldimp(Zs, Ps, Pec)

    % --- Z0: fixed from the canal diameter, or refined from the data (old script) ---
    Z0d = Z0;
    if strcmpi(params.z0_method, 'surge') && meas.driver_ok(d)
        try
            zl = Zec_raw;
            zl(1) = zl(2);                    % DC bin of Zs is NaN
            if any(~isfinite(zl))
                error('Zec has non-finite bins');
            end
            zo_est = surge(zl, Z0, params.surge_fdw);
            if ~isfinite(zo_est) || ~isreal(zo_est) || zo_est <= 0
                error('surge returned %g', zo_est);
            end
            Z0d = zo_est;
        catch me
            ec.notes{end+1} = sprintf( ...
                'Driver %d: surge Z0 failed (%s); used the fixed-tube value.', drv, me.message);
        end
    end

    % R and forward pressure never divide by Zec, so they stay finite at nulls
    R_raw = (Zs.*Pec - Z0d.*dP) ./ (Zs.*Pec + Z0d.*dP);
    Pfor  = (Pec + Z0d .* dP ./ Zs) / 2;

    % --- Optional smoothing of Zec (zsmo: restrict the reflectance's time response) ---
    Zec      = Zec_raw;
    R        = R_raw;
    smoothed = false;
    if params.zec_smooth && meas.driver_ok(d)
        try
            zl = Zec_raw;
            zl(1) = zl(2);
            if any(~isfinite(zl))
                error('Zec has non-finite bins');
            end
            Zsm = zsmo(zl, Z0d, cm.fs);
            Zsm(1) = NaN;
            if any(~isfinite(Zsm(2:end)))
                error('smoothed Zec has non-finite bins');
            end
            Zec      = Zsm;
            R        = (Zec - Z0d) ./ (Zec + Z0d);
            smoothed = true;
        catch me
            ec.notes{end+1} = sprintf( ...
                'Driver %d: Zec smoothing skipped (%s); showing raw.', drv, me.message);
        end
    end

    spl = 20*log10(abs(Pec)  * scale);
    fpl = 20*log10(abs(Pfor) * scale);
    spl(~isfinite(spl)) = NaN;
    fpl(~isfinite(fpl)) = NaN;

    snr = 20*log10(abs(Pec) ./ abs(meas.H_noise(:, d)));

    inb = band & isfinite(spl) & isfinite(fpl);

    ec.Pec(:, d)     = Pec;
    ec.H_noise(:, d) = meas.H_noise(:, d);
    ec.Zs(:, d)      = Zs;
    ec.Ps(:, d)      = Ps;
    ec.Zec(:, d)     = Zec;
    ec.R(:, d)       = R;
    ec.R_raw(:, d)   = R_raw;
    ec.Zec_raw(:, d) = Zec_raw;
    ec.Z0_used(d)    = Z0d;
    ec.zec_smoothed(d) = smoothed;
    ec.Pfor(:, d)    = Pfor;
    ec.spl_at_ref_db(:, d) = spl;
    ec.fpl_at_ref_db(:, d) = fpl;
    ec.snr_bin_db(:, d)    = snr;
    ec.valid(:, d)         = inb;

    if ~meas.driver_ok(d)
        ec.flags{end+1} = sprintf('Driver %d: no usable measurement.', drv);
        continue
    end
    if ~any(inb)
        ec.flags{end+1} = sprintf('Driver %d: no valid bins in %g-%g Hz.', ...
            drv, params.band_hz(1), params.band_hz(2));
        continue
    end

    % --- SNR ---
    ec.snr_db(d) = median(snr(inb));
    if ec.snr_db(d) < params.min_snr_db
        dflags{end+1} = sprintf('Driver %d: median SNR %.1f dB, below %g dB.', ...
            drv, ec.snr_db(d), params.min_snr_db); %#ok<AGROW>
    end

    % --- Seal: a sealed canal is compliant at low frequency (~ -90 deg) ---
    lb = leak_bins & isfinite(Zec);
    if any(lb)
        ec.leak_phase_deg(d) = mean(angle(Zec(lb))) * 180/pi;   % = -(admittance phase), as in the old script
        if ec.leak_phase_deg(d) > params.leak_phase_deg
            dflags{end+1} = sprintf( ...
                ['Driver %d: ear impedance phase at %g-%g Hz is %.0f deg ' ...
                 '(a sealed ear is near -90). Possible leak; reseat the probe.'], ...
                drv, params.leak_band_hz(1), params.leak_band_hz(2), ...
                ec.leak_phase_deg(d)); %#ok<AGROW>
        end
    else
        ec.notes{end+1} = sprintf('Driver %d: no bins in leak_band_hz; seal not checked.', drv);
    end

    % --- Leak, second criterion: low-frequency absorbance (old script, Groon et al.) ---
    lb2 = leak_bins & isfinite(R);
    if any(lb2)
        ec.absorbance_lf(d) = mean(1 - abs(R(lb2)).^2);
        if ec.absorbance_lf(d) > params.leak_max_absorbance_lf
            dflags{end+1} = sprintf( ...
                ['Driver %d: low-frequency absorbance %.2f at %g-%g Hz is above %.2f. ' ...
                 'Possible leak; reseat the probe.'], ...
                drv, ec.absorbance_lf(d), params.leak_band_hz(1), params.leak_band_hz(2), ...
                params.leak_max_absorbance_lf); %#ok<AGROW>
        end
    end

    % --- First half-wave resonance, as findHalfWaveRes (peak of the mic level) ---
    kp = find(freq >= 5000 & freq <= 12000 & isfinite(spl));
    if numel(kp) >= 3
        yk  = spl(kp);
        loc = find(yk(2:end-1) > yk(1:end-2) & yk(2:end-1) >= yk(3:end)) + 1;
        if ~isempty(loc)
            [~, ib] = max(yk(loc));
            ec.fres_khz(d) = freq(kp(loc(ib))) / 1000;
            ec.notes{end+1} = sprintf('Driver %d: first half-wave resonance %.2f kHz.', ...
                drv, ec.fres_khz(d));
        end
    end

    % % --- Passivity: |R| > 1 means the source model does not fit this ear ---
    % ec.nonpassive_frac(d) = mean(abs(R(inb)) > params.max_reflectance);
    % if ec.nonpassive_frac(d) > params.max_nonpassive_frac
    %     dflags{end+1} = sprintf( ...
    %         ['Driver %d: |R| > %.2f in %.0f%% of the band. The probe cal may ' ...
    %          'not describe this probe now (moved tip, debris?).'], ...
    %         drv, params.max_reflectance, 100*ec.nonpassive_frac(d)); %#ok<AGROW>
    % end

    % --- Conditioning: Pec ~ Ps makes Zec (not FPL) unreliable ---
    ec.low_contrast_frac(d) = mean(abs(dP(inb)) ./ abs(Ps(inb)) < params.min_source_contrast);
    if ec.low_contrast_frac(d) > params.max_low_contrast_frac
        dflags{end+1} = sprintf( ...
            ['Driver %d: ear pressure is within %.0f%% of the source pressure ' ...
             'in %.0f%% of the band, so Zec is poorly determined there.'], ...
            drv, 100*params.min_source_contrast, 100*ec.low_contrast_frac(d)); %#ok<AGROW>
    end

    ec.pass(d) = isempty(dflags);
    ec.flags   = [ec.flags, dflags];
end

if all(ec.zec_smoothed)
    sm_txt = 'smoothed with zsmo';
elseif any(ec.zec_smoothed)
    sm_txt = 'smoothed for some drivers only';
else
    sm_txt = 'not smoothed';
end
ec.notes{end+1} = sprintf( ...
    ['Z0 (%s) %s vs fixed tube %.3g. Zec %s; raw kept in Zec_raw / R_raw, ' ...
     'FPL uses unsmoothed data.'], ...
    params.z0_method, mat2str(ec.Z0_used, 3), Z0, sm_txt);

if ~fit.ok
    ec.flags{end+1} = 'The probe cal fit did not pass.';
end

if isfield(cf, 'fit_band_hz')
    ec.notes{end+1} = sprintf( ...
        ['Probe cal error was checked over %.0f-%.0f Hz. FPL outside that ' ...
         'band relies on an unverified source estimate; the tone sweep ' ...
         'cross-check covers it.'], cf.fit_band_hz(1), cf.fit_band_hz(2));
end

ec.ok        = all(ec.pass) && fit.ok;
ec.target    = target;
ec.level_ref = ['dB re 20 uPa rms, for a sinusoid of digital peak ref_peak ' ...
                'at 0 dB attenuation'];

%% --- Conditions and provenance ---

c = cm;
c.probe_cal_file        = probe_cal_path;
c.probe_cal_fitted_at   = cf.fitted_at;
c.probe_cal_ok          = fit.ok;
if isfield(cf, 'fit_band_hz')
    c.probe_cal_fit_band_hz = cf.fit_band_hz;
end
c.canal_diam_cm = d_cm;
c.canal_temp_c  = params.canal_temp_c;
c.Z0            = Z0;
c.z0_method     = params.z0_method;
c.zec_smooth    = params.zec_smooth;
c.band_hz       = params.band_hz;
c.target        = target;
c.computed_at   = datetime('now');

ec.conditions = c;

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function mismatch(name, v_ear, v_cal)
error('earcal_compute:conditionMismatch', ...
    ['Ear measurement and probe cal differ in %s (ear: %s, probe cal: %s).\n' ...
     'Zec and FPL would be wrong. Use a probe cal made under the same conditions.'], ...
    name, val2str(v_ear), val2str(v_cal));
end

function s = val2str(v)
if ischar(v) || isstring(v)
    s = char(v);
else
    s = mat2str(v);
end
end
