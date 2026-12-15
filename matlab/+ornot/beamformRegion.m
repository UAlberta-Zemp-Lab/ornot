function beamformed = beamformRegion(registerIndex, pushParameters, outputPoints, complexOutput, options)
% Computes one region from a parameter register that has already been pushed. Register data is
% reused sequentially, so a data frame must be read back before the next region is computed.
arguments (Input)
    registerIndex(1,1) uint32
    pushParameters(1,1) OGLBeamformerPushParameters
    outputPoints(1,3) double
    complexOutput(1,1) logical
    options.Data = []
    options.DataDescriptor = []
    options.ReadBack(1,1) logical = true
end
arguments (Output)
    beamformed
end

if ~isempty(options.Data)
    checkLibrary(calllib('ogl_beamformer_lib', 'beamformer_push_data_with_compute', ...
        interleaveComplex(options.Data), struct(options.DataDescriptor), struct(pushParameters), registerIndex));
else
    checkLibrary(calllib('ogl_beamformer_lib', 'beamformer_start_compute', ...
        struct(pushParameters), registerIndex));
end

beamformed = [];
if ~options.ReadBack
    return
end

outputPoints = max(1, outputPoints);
outputCount = prod(outputPoints) * (1 + double(complexOutput));
output = libpointer('singlePtr', zeros(1, outputCount, 'single'));

checkLibrary(calllib('ogl_beamformer_lib', 'beamformer_get_last_frames', ...
    output, uint64(4*outputCount), uint32(1)));

if complexOutput
    beamformed = complex(output.Value(1:2:end), output.Value(2:2:end));
else
    beamformed = output.Value;
end
beamformed = squeeze(reshape(beamformed, outputPoints));
end

function data = interleaveComplex(data)
% The beamformer expects complex samples as interleaved real/imag pairs.
if isreal(data)
    return
end
interleaved = zeros(2*numel(data), 1, class(data));
interleaved(1:2:end) = real(data(:));
interleaved(2:2:end) = imag(data(:));
data = interleaved;
end

function checkLibrary(ok)
if ~ok
    errmsg = calllib('ogl_beamformer_lib', 'beamformer_get_last_error_string');
    error('ornot:beamformRegion:LibraryError', 'beamformer error: %s', errmsg);
end
end
