classdef BeamformSettings
    properties
        regions ornot.Region
        interpolation_mode(1,1) OGLBeamformerInterpolationMode
        receive_fnumber(1,1) single = 0;
        demodulate(1,1) logical = true;
        delay_and_sum(1,1) logical = true;
        coherency_weighting(1,1) logical = false;
        decimation_rate(1,1) uint8 = 1;
        average_frame(1,1) uint8 = 0;
        timeout_milliseconds(1,1) uint32 = 10*1e3;
    end
end