function tag = sfoae_make_file_tag(params)
% Measure-specific part of the SFOAE file name: sweep direction and levels.

if isfield(params, 'sweepDirection') && params.sweepDirection == -1
    dir_str = 'down';
else
    dir_str = 'up';
end

tag = sprintf('swept-%s_P%ddB-S%ddB', dir_str, ...
    round(params.level_probe_dB), round(params.level_supp_dB));
end
