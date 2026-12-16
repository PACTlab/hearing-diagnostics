function ad = config_ad_delay(cfg, tdt)
% CONFIG_AD_DELAY  Measured DA+AD loop delay, in samples, for buffer alignment.
%
%   ad = config_ad_delay(cfg, tdt)
%
% Reads config.hardware.ad_delay_samples, measured with rigcheck_loopback
% at config.hardware.ad_delay_fs_hz. The delay depends on sample rate, so
% this errors if tdt.fs differs from the rate it was measured at.
%
% This is a RIG constant used to align record buffers with play buffers
% (tdt_play_record drops the first ad samples). It is NOT the acoustic
% delay of the probe - see config_probe_acoustic_delay.
%
% Errors rather than defaulting: a silent wrong value shifts every
% waveform in time.

if ~isfield(cfg, 'hardware') || ~isfield(cfg.hardware, 'ad_delay_samples') ...
        || isempty(cfg.hardware.ad_delay_samples)
    error('config_ad_delay:missing', ...
        ['config.hardware.ad_delay_samples is not set. Measure it with ' ...
         'rigcheck_loopback and set it in config_edit.']);
end
ad = cfg.hardware.ad_delay_samples;
if ~isscalar(ad) || ad ~= round(ad) || ad < 0 || ad > 2000
    error('config_ad_delay:invalid', ...
        'ad_delay_samples must be a whole number of samples (got %s).', mat2str(ad));
end

if ~isfield(cfg.hardware, 'ad_delay_fs_hz') || isempty(cfg.hardware.ad_delay_fs_hz)
    error('config_ad_delay:noFs', ...
        ['config.hardware.ad_delay_fs_hz is not set - the delay is only ' ...
         'valid at the rate it was measured.']);
end

if ~isempty(tdt) && isfield(tdt, 'fs')
    if abs(tdt.fs - cfg.hardware.ad_delay_fs_hz) > 0.5
        error('config_ad_delay:fsMismatch', ...
            ['AD delay was measured at %g Hz but the rig is running at %g Hz. ' ...
             'Re-measure with rigcheck_loopback at this rate.'], ...
            cfg.hardware.ad_delay_fs_hz, tdt.fs);
    end
    if isfield(tdt, 'ADdelay') && ~isempty(tdt.ADdelay) && tdt.ADdelay ~= ad
        warning('config_ad_delay:tdtInitStale', ...
            ['tdt.ADdelay from tdt_init is %d but config says %d (measured). ' ...
             'Using %d. Update tdt_init to read config_ad_delay.'], ...
            tdt.ADdelay, ad, ad);
    end
end
end
