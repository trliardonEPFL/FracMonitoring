function [syntheticTrace, info] = syntheticRickerArrival(time_s, distance_m, Vp_mps, f0_Hz, varargin)
% syntheticRickerArrival - Build a simple onset-aligned Ricker arrival
%
% GEL - EPFL - 2026
%
% This helper creates a simplified synthetic P-wave trace for one
% source-receiver path. The propagation model is intentionally minimal:
% direct travel only, one scalar velocity, and a Ricker source wavelet.
%
% The physical arrival is interpreted as the onset of the signal. Since a
% Ricker wavelet has infinite support, the onset is approximated by placing
% the wavelet peak a fixed number of dominant periods after the travel time.
%
% Usage
%   t = (0:nSamples-1) / Fs;
%   [synth, info] = syntheticRickerArrival(t, distance_m, Vp_mps, f0_Hz);
%
% Required inputs
%   time_s      : time vector in seconds
%   distance_m  : source-receiver distance in metres
%   Vp_mps      : P-wave velocity in m/s
%   f0_Hz       : Ricker central frequency in Hz
%
% Optional name-value inputs
%   "LaunchTime_s"       : source launch time in seconds (default 0)
%   "Amplitude"          : wavelet amplitude scaling (default 1)
%   "Polarity"           : +1 / -1 or "positive" / "negative" (default +1)
%   "OnsetCycles"        : onset-to-peak offset in wavelet cycles
%                          (default 1.5)
%   "ArrivalReference"   : "onset" or "peak" (default "onset")
%
% Outputs
%   syntheticTrace : synthetic trace with same shape as time_s
%   info           : struct with arrival and peak timing metadata

p = inputParser;
addRequired(p, "time_s", @(x) isnumeric(x) && isvector(x) && ~isempty(x));
addRequired(p, "distance_m", @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x >= 0);
addRequired(p, "Vp_mps", @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x > 0);
addRequired(p, "f0_Hz", @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x > 0);
addParameter(p, "LaunchTime_s", 0, @(x) isnumeric(x) && isscalar(x) && isfinite(x));
addParameter(p, "Amplitude", 1, @(x) isnumeric(x) && isscalar(x) && isfinite(x));
addParameter(p, "Polarity", 1, @(x) isValidPolarity(x));
addParameter(p, "OnsetCycles", 1.5, @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x >= 0);
addParameter(p, "ArrivalReference", "onset", @(x) any(strcmpi(string(x), ["onset","peak"])));
parse(p, time_s, distance_m, Vp_mps, f0_Hz, varargin{:});

timeShape = size(time_s);
time_s = double(time_s(:));

distance_m = double(p.Results.distance_m);
Vp_mps = double(p.Results.Vp_mps);
f0_Hz = double(p.Results.f0_Hz);
launchTime_s = double(p.Results.LaunchTime_s);
amplitude = double(p.Results.Amplitude);
onsetCycles = double(p.Results.OnsetCycles);
arrivalReference = lower(string(p.Results.ArrivalReference));
polarity = resolvePolarity(p.Results.Polarity);

travelTime_s = distance_m / Vp_mps;
arrivalTime_s = launchTime_s + travelTime_s;
peakOffset_s = onsetCycles / f0_Hz;

switch arrivalReference
    case "onset"
        peakTime_s = arrivalTime_s + peakOffset_s;
        onsetTime_s = arrivalTime_s;
    case "peak"
        peakTime_s = arrivalTime_s;
        onsetTime_s = arrivalTime_s - peakOffset_s;
    otherwise
        error('syntheticRickerArrival:UnknownArrivalReference', ...
            'Unknown arrival reference "%s".', arrivalReference)
end

tau = time_s - peakTime_s;
argument = pi * f0_Hz * tau;
syntheticTrace = polarity * amplitude * (1 - 2 * argument.^2) .* exp(-argument.^2);
syntheticTrace = reshape(syntheticTrace, timeShape);

info = struct( ...
    'launchTime_s', launchTime_s, ...
    'travelTime_s', travelTime_s, ...
    'arrivalTime_s', arrivalTime_s, ...
    'onsetTime_s', onsetTime_s, ...
    'peakTime_s', peakTime_s, ...
    'peakOffset_s', peakOffset_s, ...
    'distance_m', distance_m, ...
    'Vp_mps', Vp_mps, ...
    'f0_Hz', f0_Hz, ...
    'amplitude', amplitude, ...
    'polarity', polarity, ...
    'arrivalReference', char(arrivalReference), ...
    'onsetCycles', onsetCycles);
end

function tf = isValidPolarity(value)
if isnumeric(value)
    tf = isscalar(value) && isfinite(value) && any(value == [-1, 1]);
    return;
end

if ischar(value) || isstring(value)
    tf = any(strcmpi(string(value), ["positive","negative","+","-"]));
    return;
end

tf = false;
end

function polarity = resolvePolarity(value)
if isnumeric(value)
    polarity = double(value);
    return;
end

switch lower(string(value))
    case {"positive","+"}
        polarity = 1;
    case {"negative","-"}
        polarity = -1;
    otherwise
        error('syntheticRickerArrival:UnknownPolarity', ...
            'Unknown polarity "%s".', string(value))
end
end
