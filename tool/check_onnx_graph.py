import sys
import numpy as np
import onnx
import onnxruntime as ort

def main():
    model_path = 'assets/cgm_model.onnx'
    print(f"Loading {model_path}...")
    model = onnx.load(model_path)
    onnx.checker.check_model(model)
    print("ONNX model structure is valid!")

    session = ort.InferenceSession(model_path, providers=['CPUExecutionProvider'])
    inputs = session.get_inputs()
    outputs = session.get_outputs()

    print("\n--- Model Inputs ---")
    for inp in inputs:
        print(f"  Name: {inp.name}, Shape: {inp.shape}, Type: {inp.type}")

    print("\n--- Model Outputs ---")
    for out in outputs:
        print(f"  Name: {out.name}, Shape: {out.shape}, Type: {out.type}")

    # Generate dummy input: temporal [1, 6, 3], static [1, 5]
    temporal_data = np.zeros((1, 6, 3), dtype=np.float32)
    static_data = np.zeros((1, 5), dtype=np.float32)

    # Map inputs dynamically
    feed_dict = {}
    for inp in inputs:
        if 'temporal' in inp.name.lower() or inp.shape[1:] == [6, 3]:
            feed_dict[inp.name] = temporal_data
        elif 'static' in inp.name.lower() or inp.shape[1:] == [5]:
            feed_dict[inp.name] = static_data
        else:
            print(f"Unrecognized input: {inp.name}")

    results = session.run(None, feed_dict)
    probs = results[0][0]
    print(f"\nForward pass successful!")
    print(f"Output probabilities: [Normal={probs[0]:.4f}, Hypo={probs[1]:.4f}, Hyper={probs[2]:.4f}]")
    print(f"Probabilities sum: {np.sum(probs):.4f}")

    assert np.all(np.isfinite(probs)), "Probabilities must be finite"
    assert np.isclose(np.sum(probs), 1.0, atol=1e-3), "Probabilities must sum to ~1.0"
    print("\nALL ONNX SANITY CHECKS PASSED!\n")

if __name__ == '__main__':
    main()
