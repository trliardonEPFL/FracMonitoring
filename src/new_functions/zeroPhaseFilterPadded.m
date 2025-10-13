function yOut = zeroPhaseFilterPadded(b, a, x)

% zeroPhaseFilterPadded - Zero-phase Butterworth filtering with symmetric padding
%
% Written by GPT-4o // Prompter: Tristan Liardon
%
% This function applies zero-phase Butterworth filtering to a 1D signal using
% symmetric reflection padding and forward-backward filtering to avoid phase
% distortion. Padding is reflected and scaled to maintain continuity at the edges.
%
% INPUTS:
%   b, a - Butterworth filter coefficients (as returned by `butter`)
%   x    - Input signal (1D array or column vector)
%
% OUTPUTS:
%   yOut - Filtered signal, same size as input, with zero-phase distortion
%
% Notes:
%   - Padding length is 3 times the filter length (limited to signal length).
%   - Padding uses reflected values to reduce boundary artifacts.
%   - Filtering is applied forward and then backward on the flipped signal.
%   - Final output excludes the padding to match original signal length.


x = x(:);  % ensure column vector
nPad = 3 * max(length(a), length(b));
nPad = min(nPad, length(x) - 1);  % avoid over-padding

% Reflect padding
prePad  = 2*x(1) - x((nPad+1):-1:2);
postPad = 2*x(end) - x((end-1):-1:end-nPad);

xPad = [prePad; x; postPad];

% Forward-backward filtering
yPad = filter(b, a, xPad);
yPad = filter(b, a, flipud(yPad));
yOut = flipud(yPad);

% Remove padding
yOut = yOut(nPad+1:end-nPad);
end