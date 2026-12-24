function tag = memr_make_file_tag(params)
% Returns the measure specific file tag. By default, file tag is
% Subject_Date_Measure_Ear_ then some measure specific info which is defined here.
%
% Example: swept_click20att_elic95FPL
%   click level: 20 dB attenuation ('att'), or dB peFPL / peSPL
%   elic  level: the level at the TOP of the sweep

switch lower(params.stim_type)
    case 'swept'
        type_str = 'swept';
    case 'discrete'
        type_str = 'discrete';
    otherwise
        type_str = 'other';
end

tag = sprintf('%s_click%s_elic%s', type_str, ...
    levelStr(params.click_cal_type, params.click_level), ...
    levelStr(params.elic_cal_type,  params.elic_level_top));
end

function s = levelStr(cal_type, level)
switch lower(cal_type)
    case 'atten'
        unit = 'att';
    case 'fpl'
        unit = 'FPL';
    case 'spl'
        unit = 'SPL';
    otherwise
        unit = 'x';
end
s = sprintf('%d%s', round(level), unit);
end
