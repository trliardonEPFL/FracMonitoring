function [syntheticTrace, info] = syntheticMorletArrival(time_s, distance_m, Vp_mps, f0_Hz, varargin)
% syntheticMorletArrival - Build a simple onset-aligned Morlet arrival
%
% GEL - EPFL - 2026
%
% This helper creates a simplified synthetic P-wave trace for one
% source-receiver path using a Morlet-style wave packet: a cosine carrier
% modulated by a Gaussian envelope.
%
% The physical arrival is interpreted as the onset of the packet. Because
% the Gaussian has infinite support, the onset is approximated as the point
% lying 3 sigma before the envelope center. The envelope width is driven by
% the number of cycles that should contain most of the visible energy.
%
% Usage
%   t = (0:nSamples-1) / Fs;
%   [synth, info] = syntheticMorletArrival(t, distance_m, Vp_mps, f0_Hz);
%
% Required inputs
%   time_s      : time vector in seconds
%   distance_m  : source-receiver distance in metres
%   Vp_mps      : P-wave velocity in m/s
%   f0_Hz       : carrier frequency in Hz
%
% Optional name-value inputs
%   "LaunchTime_s"       : source launch time in seconds (default 0)
%   "Amplitude"          : wavelet amplitude scaling (default 1)
%   "Polarity"           : +1 / -1 or "positive" / "negative" (default +1)
%   "NumCycles"          : number of cycles containing most visible energy
%                          (default 5)
%   "ArrivalReference"   : "onset" or "center" (default "onset")
%
% Outputs
%   syntheticTrace : synthetic trace with same shape as time_s
%   info           : struct with arrival and envelope timing metadata

p = inputParser;
addRequired(p, "time_s", @(x) isnumeric(x) && isvector(x) && ~isempty(x));
addRequired(p, "distance_m", @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x >= 0);
addRequired(p, "Vp_mps", @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x > 0);
addRequired(p, "f0_Hz", @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x > 0);
addParameter(p, "LaunchTime_s", 0, @(x) isnumeric(x) && isscalar(x) && isfinite(x));
addParameter(p, "Amplitude", 1, @(x) isnumeric(x) && isscalar(x) && isfinite(x));
addParameter(p, "Polarity", 1, @(x) isValidPolarity(x));
addParameter(p, "NumCycles", 5, @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x > 0);
addParameter(p, "ArrivalReference", "onset", @(x) any(strcmpi(string(x), ["onset","center"])));
parse(p, time_s, distance_m, Vp_mps, f0_Hz, varargin{:});

timeShape = size(time_s);
time_s = double(time_s(:));

distance_m = double(p.Results.distance_m);
Vp_mps = double(p.Results.Vp_mps);
f0_Hz = double(p.Results.f0_Hz);
launchTime_s = double(p.Results.LaunchTime_s);
amplitude = double(p.Results.Amplitude);
numCycles = double(p.Results.NumCycles);
arrivalReference = lower(string(p.Results.ArrivalReference));
polarity = resolvePolarity(p.Results.Polarity);

travelTime_s = distance_m / Vp_mps;
arrivalTime_s = launchTime_s + travelTime_s;

% The interval +/-3 sigma contains almost all visible energy.
sigma_t = numCycles / (6 * f0_Hz);
centerOffset_s = 3 * sigma_t;

switch arrivalReference
    case "onset"
        centerTime_s = arrivalTime_s + centerOffset_s;
        onsetTime_s = arrivalTime_s;
    case "center"
        centerTime_s = arrivalTime_s;
        onsetTime_s = arrivalTime_s - centerOffset_s;
    otherwise
        error('syntheticMorletArrival:UnknownArrivalReference', ...
            'Unknown arrival reference "%s".', arrivalReference)
end

tau = time_s - centerTime_s;
envelope = exp(-(tau.^2) / (2 * sigma_t^2));
carrier = cos(2 * pi * f0_Hz * tau);
syntheticTrace = polarity * amplitude * envelope .* carrier;
syntheticTrace = reshape(syntheticTrace, timeShape);

info = struct( ...
    'launchTime_s', launchTime_s, ...
    'travelTime_s', travelTime_s, ...
    'arrivalTime_s', arrivalTime_s, ...
    'onsetTime_s', onsetTime_s, ...
    'centerTime_s', centerTime_s, ...
    'sigma_t_s', sigma_t, ...
    'distance_m', distance_m, ...
    'Vp_mps', Vp_mps, ...
    'f0_Hz', f0_Hz, ...
    'amplitude', amplitude, ...
    'polarity', polarity, ...
    'arrivalReference', char(arrivalReference), ...
    'numCycles', numCycles);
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
        error('syntheticMorletArrival:UnknownPolarity', ...
            'Unknown polarity "%s".', string(value))
end
end
