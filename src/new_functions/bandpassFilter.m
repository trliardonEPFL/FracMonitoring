function filtered = bandpassFilter(data2filt, Fs, lowfreq, highfreq, order)
% bandpassFilter - Apply zero-phase bandpass filtering to 4D acoustic data
%
%   GEL - EPFL - 2025 | Tristan Liardon
%
%   filtered = bandpassFilter(data2filt, Fs, lowfreq, highfreq, order)
%
%   Applies a Butterworth bandpass filter (zero-phase) to a 4D acoustic dataset.
%   The filter is designed using the given frequency band and applied in both
%   forward and backward directions to avoid phase distortion.
%
%   INPUTS:
%     data2filt : 4D array of raw signals [sequence, time, source, receiver]
%     Fs        : Sampling frequency (Hz)
%     lowfreq   : Lower cutoff frequency (Hz)
%     highfreq  : Upper cutoff frequency (Hz)
%     order     : Order of the Butterworth filter
%
%   OUTPUT:
%     filtered  : Filtered signal array of same size as input
%
%   NOTE:
%     - Uses a custom function 'butterworthFilter' to design the filter
%     - Uses 'zeroPhaseFilterPadded' for forward-backward zero-phase filtering

% Normalize cutoff frequencies to Nyquist frequency
wn = [lowfreq, highfreq] / (Fs / 2);

% Design Butterworth bandpass filter
[b, a] = butterworthFilter(order, wn, 'bandpass');

% Initialize output array
filtered = data2filt;

% Apply zero-phase filtering to each [sequence, all time points, source, receiver] trace
for iseq = 1:size(data2filt, 1)
    for isrc = 1:size(data2filt, 3)
        for ircv = 1:size(data2filt, 4)
            trace = data2filt(iseq, :, isrc, ircv);
            filtered(iseq, :, isrc, ircv) = zeroPhaseFilterPadded(b, a, trace);
        end
    end
end

end
