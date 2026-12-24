#!/usr/bin/env python3
"""Makes App/Garage/CarFinder.mlmodel from Google's MagicTouch model, which finds the thing at a point
in a picture. Needs `pip install tflite coremltools`. Usage: car-finder.py magic_touch.tflite out.mlmodel

The .tflite file comes from https://storage.googleapis.com/mediapipe-models/interactive_segmenter/magic_touch/float32/latest/magic_touch.tflite

In: 4 x 512 x 512, the picture's red, green and blue from 0 to 1 and a layer with a dot at the point.
Out: 1 x 256 x 256, how sure the model is, before the sigmoid. The app enlarges it itself, which
gives the same result as the model's own last step and leaves the phone less to do.
"""
import sys

import coremltools
import numpy as np
import tflite
from coremltools.models import datatypes
from coremltools.models.neural_network import NeuralNetworkBuilder, quantization_utils

model = tflite.Model.GetRootAsModel(open(sys.argv[1], "rb").read(), 0)
graph = model.Subgraphs(0)
KINDS = {value: name for name, value in vars(tflite.BuiltinOperator).items() if isinstance(value, int)}
OPTIONS = {
    "CONV_2D": tflite.Conv2DOptions,
    "DEPTHWISE_CONV_2D": tflite.DepthwiseConv2DOptions,
    "RESIZE_BILINEAR": tflite.ResizeBilinearOptions,
}
builder = NeuralNetworkBuilder(
    [("input", datatypes.Array(4, 512, 512))], [("output", datatypes.Array(1, 256, 256))], disable_rank5_shape_mapping=False
)
weights, names = {}, {}


def constant(i):
    if i in weights:
        return weights[i]
    tensor = graph.Tensors(i)
    kind = {tflite.TensorType.FLOAT32: np.float32, tflite.TensorType.FLOAT16: np.float16}[tensor.Type()]
    return np.frombuffer(model.Buffers(tensor.Buffer()).DataAsNumpy().tobytes(), kind).reshape(tensor.ShapeAsNumpy()).astype(np.float32)


def activation(options, name, source, target):
    """Adds what follows a layer, and returns the name the layer itself has to write to."""
    kind = options.FusedActivationFunction()
    if kind == tflite.ActivationFunctionType.NONE:
        return target, lambda: None
    raw = target + "_raw"
    if kind == tflite.ActivationFunctionType.RELU:
        return raw, lambda: builder.add_activation(name + "_relu", "RELU", raw, target)
    assert kind == tflite.ActivationFunctionType.RELU6
    # min(relu(x), 6), written as 6 - relu(6 - relu(x)), which every iOS version has.
    def relu6():
        builder.add_activation(name + "_relu", "RELU", raw, raw + "1")
        builder.add_activation(name + "_flip", "LINEAR", raw + "1", raw + "2", [-1.0, 6.0])
        builder.add_activation(name + "_top", "RELU", raw + "2", raw + "3")
        builder.add_activation(name + "_back", "LINEAR", raw + "3", target, [-1.0, 6.0])
    return raw, relu6


names[graph.Inputs(0)] = "input"
last = graph.OperatorsLength() - 1
skipped_resize = None
for k in range(graph.OperatorsLength()):
    op = graph.Operators(k)
    kind = KINDS[model.OperatorCodes(op.OpcodeIndex()).BuiltinCode()]
    ins, out = op.InputsAsNumpy().tolist(), op.OutputsAsNumpy().tolist()[0]
    if kind == "DEQUANTIZE":
        weights[out] = constant(ins[0])
        continue
    if k == last:
        assert kind == "LOGISTIC"
        break
    name, target = f"l{k}", "output" if k == last - 1 else f"t{out}"
    names[out] = target
    options = None
    if kind in OPTIONS:
        options = OPTIONS[kind]()
        table = op.BuiltinOptions()
        options.Init(table.Bytes, table.Pos)
    if kind in ("CONV_2D", "DEPTHWISE_CONV_2D"):
        w, b = constant(ins[1]), constant(ins[2])
        depthwise = kind == "DEPTHWISE_CONV_2D"
        # From (out, h, w, in) or (1, h, w, out) to (h, w, in, out).
        w = w.transpose(1, 2, 0, 3) if depthwise else w.transpose(1, 2, 3, 0)
        assert options.DilationWFactor() == 1
        raw, then = activation(options, name, names[ins[0]], target)
        builder.add_convolution(
            name, kernel_channels=w.shape[2], output_channels=w.shape[3], height=w.shape[0], width=w.shape[1],
            stride_height=options.StrideH(), stride_width=options.StrideW(),
            border_mode="valid" if options.Padding() == tflite.Padding.VALID else "same",
            same_padding_asymmetry_mode="BOTTOM_RIGHT_HEAVY",
            groups=w.shape[3] if depthwise else 1, W=w, b=b, has_bias=True, input_name=names[ins[0]], output_name=raw,
        )
        then()
    elif kind in ("ADD", "MUL"):
        builder.add_elementwise(name, [names[i] for i in ins], target, "ADD" if kind == "ADD" else "MULTIPLY")
    elif kind == "CONCATENATION":
        builder.add_elementwise(name, [names[i] for i in ins], target, "CONCAT")
    elif kind == "LOGISTIC":
        builder.add_activation(name, "SIGMOID", names[ins[0]], target)
    elif kind == "MEAN":
        builder.add_pooling(name, 1, 1, 1, 1, "AVERAGE", "VALID", names[ins[0]], target, is_global=True)
    elif kind == "RESIZE_BILINEAR":
        assert options.HalfPixelCenters() and not options.AlignCorners()
        if k == last - 2:
            names[out] = names[ins[0]]
            continue
        # iOS 13 can't enlarge around pixel middles by itself: repeat the edge, spread each pixel
        # over 4 x 4, and cut the edge off again.
        channels = int(graph.Tensors(ins[0]).ShapeAsNumpy()[3])
        line = np.array([0.25, 0.75, 0.75, 0.25], np.float32)
        spread = np.repeat(np.outer(line, line)[:, :, None, None], channels, axis=2)
        builder.add_padding(name + "_pad", 1, 1, 1, 1, input_name=names[ins[0]], output_name=target + "_pad", padding_type="replication")
        builder.add_convolution(
            name, kernel_channels=channels, output_channels=channels, height=4, width=4, stride_height=2, stride_width=2,
            border_mode="valid", groups=channels, W=spread, b=None, has_bias=False, is_deconv=True,
            input_name=target + "_pad", output_name=target + "_big",
        )
        builder.add_crop(name + "_crop", 3, 3, 3, 3, [0, 0], [target + "_big"], target)
    else:
        raise SystemExit(f"No rule for {kind}")

builder.spec.description.metadata.shortDescription = "Finds the thing at a point in a picture."
builder.spec.description.metadata.author = "Google (MediaPipe MagicTouch), converted for Kudari"
builder.spec.description.metadata.license = "Apache License 2.0"
half = quantization_utils.quantize_weights(coremltools.models.MLModel(builder.spec, skip_model_load=True), nbits=16)
spec = half if not hasattr(half, "get_spec") else half.get_spec()
coremltools.utils.save_spec(spec, sys.argv[2])
print("spec version", spec.specificationVersion)
