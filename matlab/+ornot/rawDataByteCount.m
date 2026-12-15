function byteCount = rawDataByteCount(bp)
arguments (Input)
    bp(1,1) ornot.BeamformParameters
end
arguments (Output)
    byteCount(1,1) double
end

unitSize = ornot.dataKindByteCount(bp.raw_data_kind) * double(bp.sample_count);
acquisitionCount = double(bp.receive_event_count) ...
    * double(bp.data_frame_count) * double(bp.ensemble_count);
receiveOrientations = bp.ReceiveOrientations();
channelCount = bp.element_count(uint32(receiveOrientations(1)));
switch bp.data_layout_kind
    case ZBP.DataLayoutKind.Block
        parameters = bp.block_data_layout_parameters;
        unitCount = acquisitionCount * channelCount;
        if parameters.units_per_block == 0 || parameters.block_size == 0
            byteCount = unitCount * unitSize;
        else
            byteCount = ceil(unitCount / double(parameters.units_per_block)) ...
                * double(parameters.block_size);
        end
    case ZBP.DataLayoutKind.VsxPageSet
        parameters = bp.vsx_page_data_layout_parameters;
        assert(parameters.units_per_stack > 0 ...
            && parameters.page_count >= ceil(acquisitionCount / double(parameters.units_per_stack)) ...
            && parameters.stack_channel_count >= channelCount ...
            && parameters.stack_height >= unitSize * parameters.units_per_stack, ...
            'ornot:rawDataByteCount:InvalidVsxPageSetParameters', ...
            'VSX page-set parameters do not describe the data dimensions.');
        byteCount = double(parameters.page_count) * double(parameters.stack_channel_count) ...
            * double(parameters.stack_height);
    otherwise
        error('ornot:rawDataByteCount:UnsupportedLayout', ...
            'Unsupported data layout kind: %d.', int32(bp.data_layout_kind));
end
end
