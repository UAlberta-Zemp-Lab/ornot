function bytes = convertDataLayout(bytes, oldLayout, newLayout, options)
arguments (Input)
    bytes uint8
    oldLayout(1,1) ornot.BeamformParameters
    newLayout(1,1) ornot.BeamformParameters
    options.UnitIndices(:,1) uint32 = uint32.empty(0, 1)
end
arguments (Output)
    bytes uint8
end

if oldLayout.raw_data_kind == newLayout.raw_data_kind ...
        && oldLayout.sample_count == newLayout.sample_count ...
        && oldLayout.receive_event_count == newLayout.receive_event_count ...
        && isequal(oldLayout.element_count, newLayout.element_count) ...
        && oldLayout.data_frame_count == newLayout.data_frame_count ...
        && oldLayout.ensemble_count == newLayout.ensemble_count ...
        && oldLayout.data_layout_kind == newLayout.data_layout_kind ...
        && isequal(oldLayout.acquisition_precedence, newLayout.acquisition_precedence) ...
        && isequal(layoutParameters(oldLayout), layoutParameters(newLayout)) ...
        && isempty(options.UnitIndices) && isempty(oldLayout.channel_mapping) ...
        && isempty(newLayout.channel_mapping)
    return
end

oldUnitSize = ornot.dataKindByteCount(oldLayout.raw_data_kind) * double(oldLayout.sample_count);
newUnitSize = ornot.dataKindByteCount(newLayout.raw_data_kind) * double(newLayout.sample_count);
assert(oldUnitSize == newUnitSize, 'ornot:convertDataLayout:IncompatibleLayouts', ...
    'Data layouts must describe units with the same byte size.');

oldChannelCounts = channelCountsForLayout(oldLayout);
newChannelCounts = channelCountsForLayout(newLayout);
assert(isequal(oldChannelCounts, newChannelCounts), ...
    'ornot:convertDataLayout:IncompatibleLayouts', ...
    'Data layouts must describe the same receive channel count for every acquisition.');
assert(all(oldChannelCounts(:) == oldChannelCounts(1)), ...
    'ornot:convertDataLayout:IncompatibleLayouts', ...
    'Data layouts must use a consistent channel dimension across acquisitions.');
channelCount = oldChannelCounts(1);
sizes = double([oldLayout.receive_event_count, channelCount, ...
    oldLayout.data_frame_count, oldLayout.ensemble_count]);
assert(isequal(sizes, double([newLayout.receive_event_count, channelCount, ...
    newLayout.data_frame_count, newLayout.ensemble_count])), ...
    'ornot:convertDataLayout:IncompatibleLayouts', ...
    'Data layouts must describe the same logical dimensions.');

unitCount = prod(sizes);
assert(numel(bytes) >= ornot.rawDataByteCount(oldLayout), ...
    'ornot:convertDataLayout:InvalidData', 'The input byte array is too small.');

sourceChannelIndices = channelIndicesForLayout(oldLayout, channelCount);
destinationChannelIndices = channelIndicesForLayout(newLayout, channelCount);

if ~isempty(options.UnitIndices)
    expectedUnitIndexCount = double(oldLayout.receive_event_count) * double(oldLayout.data_frame_count);
    assert(numel(options.UnitIndices) == expectedUnitIndexCount ...
            && isequal(sort(double(options.UnitIndices(:))), (0:(expectedUnitIndexCount - 1)).'), ...
        'ornot:convertDataLayout:InvalidUnitIndices', ...
        'Unit indices must be a zero-based permutation with one entry per receive-event/data-frame pair.');
end

source = bytes;
bytes = zeros(1, newUnitSize * unitCount, 'uint8');
for acquisitionIndex = 0:(unitCount - 1)
    indices = logicalIndices(acquisitionIndex, sizes);
    sourceIndices = indices;
    destinationIndices = indices;
    if ~isempty(sourceChannelIndices)
        sourceIndices(2) = sourceChannelIndices( ...
            indices(2) + 1, indices(1) + 1, indices(3) + 1);
    end
    if ~isempty(destinationChannelIndices)
        destinationIndices(2) = destinationChannelIndices( ...
            indices(2) + 1, indices(1) + 1, indices(3) + 1);
    end
    oldOffset = layoutOffset(oldLayout, sourceIndices, oldUnitSize, options.UnitIndices);
    newOffset = layoutOffset(newLayout, destinationIndices, newUnitSize, uint32.empty(0, 1));
    bytes(newOffset + (1:newUnitSize)) = source(oldOffset + (1:oldUnitSize));
end
end

function channelIndices = channelIndicesForLayout(layout, channelCount)
channelIndices = zeros(channelCount, double(layout.receive_event_count), ...
    double(layout.data_frame_count));
if layout.data_layout_kind ~= ZBP.DataLayoutKind.VsxPageSet || isempty(layout.channel_mapping)
    channelIndices = [];
    return
end
assert(numel(layout.channel_mapping) == sum(double(layout.element_count)), ...
    'ornot:convertDataLayout:InvalidChannelMapping', ...
    'The channel mapping must contain row and column sections sized by element_count.');
receiveOrientations = layout.ReceiveOrientations();
[rowMapping, columnMapping] = layout.ChannelMappings();
for dataFrameIndex = 1:double(layout.data_frame_count)
    for receiveIndex = 1:double(layout.receive_event_count)
        switch receiveOrientations(receiveIndex, dataFrameIndex)
            case ZBP.RCAOrientation.Rows
                mapping = rowMapping;
            case ZBP.RCAOrientation.Columns
                mapping = columnMapping;
            case ZBP.RCAOrientation.None
                mapping = [rowMapping; columnMapping];
            otherwise
                error('ornot:convertDataLayout:InvalidReceiveOrientation', ...
                    'Unsupported receive orientation: %d.', ...
                    int32(receiveOrientations(receiveIndex, dataFrameIndex)));
        end
        assert(numel(mapping) == channelCount ...
                && all(mapping > 0) ...
                && all(mapping <= layout.vsx_page_data_layout_parameters.stack_channel_count) ...
                && numel(unique(mapping)) == channelCount, ...
            'ornot:convertDataLayout:InvalidChannelMapping', ...
            'Each active orientation mapping must select unique channels in the page set.');
        channelIndices(:, receiveIndex, dataFrameIndex) = double(mapping) - 1;
    end
end
end

function counts = channelCountsForLayout(layout, requireConsistent)
arguments
    layout(1,1) ornot.BeamformParameters
    requireConsistent(1,1) logical = false
end
orientations = layout.ReceiveOrientations();
counts = zeros(size(orientations));
counts(orientations == ZBP.RCAOrientation.Rows) = double(layout.element_count(1));
counts(orientations == ZBP.RCAOrientation.Columns) = double(layout.element_count(2));
counts(orientations == ZBP.RCAOrientation.None) = sum(double(layout.element_count));
if any(counts(:) == 0) && layout.data_layout_kind == ZBP.DataLayoutKind.VsxPageSet
    counts(counts == 0) = double(layout.vsx_page_data_layout_parameters.stack_channel_count);
end
assert(all(counts(:) > 0), 'ornot:convertDataLayout:InvalidReceiveOrientations', ...
    'Receive orientations and element counts must describe positive channel counts.');
if requireConsistent
    assert(all(counts(:) == counts(1)), 'ornot:convertDataLayout:IncompatibleLayouts', ...
        'Data layouts must use a consistent channel dimension across acquisitions.');
    counts = counts(1);
end
end

function indices = logicalIndices(index, sizes)
indices = zeros(1, 4);
indices(1) = mod(index, sizes(1));
index = floor(index / sizes(1));
indices(2) = mod(index, sizes(2));
index = floor(index / sizes(2));
indices(3) = mod(index, sizes(3));
indices(4) = floor(index / sizes(3));
end

function offset = layoutOffset(layout, indices, unitSize, unitIndices)
switch layout.data_layout_kind
    case ZBP.DataLayoutKind.Block
        unitIndex = 0;
        stride = 1;
        dimensions = [layout.receive_event_count, channelCountsForLayout(layout, true), ...
            layout.data_frame_count, layout.ensemble_count];
        parameters = layout.block_data_layout_parameters;
        for dimension = double(parameters.precedence(:)')
            unitIndex = unitIndex + indices(dimension + 1) * stride;
            stride = stride * double(dimensions(dimension + 1));
        end
        if parameters.units_per_block == 0 || parameters.block_size == 0
            offset = unitIndex * unitSize;
        else
            offset = floor(unitIndex / double(parameters.units_per_block)) * double(parameters.block_size) ...
                + mod(unitIndex, double(parameters.units_per_block)) * unitSize;
        end
    case ZBP.DataLayoutKind.VsxPageSet
        parameters = layout.vsx_page_data_layout_parameters;
        assert(parameters.units_per_stack > 0 ...
                && parameters.stack_channel_count >= channelCountsForLayout(layout, true) ...
                && parameters.stack_height >= unitSize * double(parameters.units_per_stack), ...
            'ornot:convertDataLayout:InvalidVsxPageSetParameters', ...
            'VSX page-set parameters do not describe the layout dimensions.');
        if ~isempty(unitIndices)
            expectedCount = double(layout.receive_event_count) * double(layout.data_frame_count);
            assert(numel(unitIndices) == expectedCount, ...
                'ornot:convertDataLayout:InvalidUnitIndices', ...
                'Unit indices must contain one entry per receive-event/data-frame pair.');
            tupleIndex = indices(1) + indices(3) * double(layout.receive_event_count) + 1;
            unitIndex = double(unitIndices(tupleIndex)) ...
                + indices(4) * expectedCount;
        else
            unitIndex = indices(1) + indices(3) * double(layout.receive_event_count) ...
                + indices(4) * double(layout.receive_event_count) * double(layout.data_frame_count);
        end

        stackIndex = floor(unitIndex / double(parameters.units_per_stack));
        unitIndexWithinStack = mod(unitIndex, double(parameters.units_per_stack));
        offset = stackIndex * double(parameters.stack_channel_count) * double(parameters.stack_height) ...
            + indices(2) * double(parameters.stack_height) ...
            + unitIndexWithinStack * unitSize;
    otherwise
        error('ornot:convertDataLayout:UnsupportedLayout', ...
            'Unsupported data layout kind: %d.', int32(layout.data_layout_kind));
end
offset = double(offset);
end

function parameters = layoutParameters(layout)
switch layout.data_layout_kind
    case ZBP.DataLayoutKind.Block
        parameters = layout.block_data_layout_parameters;
    case ZBP.DataLayoutKind.VsxPageSet
        parameters = layout.vsx_page_data_layout_parameters;
    otherwise
        error('ornot:convertDataLayout:UnsupportedLayout', ...
            'Unsupported data layout kind: %d.', int32(layout.data_layout_kind));
end
end