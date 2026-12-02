import AgentNotesCore
import PencilKit
import SwiftUI
import UIKit

/// The floating calculator over the page: write a sum by hand, or use the scientific keys.
/// Drag it by its top bar.
struct CalculatorPanel: View {
    let onInsert: (String) -> Void
    let onClose: () -> Void

    @State private var showsHandwriting = false
    @State private var offset = CGSize.zero
    @GestureState private var dragging = CGSize.zero

    private static let navy = Color(red: 0.17, green: 0.24, blue: 0.40)
    private static let deep = Color(red: 0.22, green: 0.30, blue: 0.47)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                tab("Handwriting", isOn: showsHandwriting) { showsHandwriting = true }
                tab("Scientific", isOn: !showsHandwriting) { showsHandwriting = false }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(Self.navy)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(.white.opacity(0.85)))
                }
                .accessibilityLabel("Close")
                .accessibilityIdentifier("calculator.close")
            }
            .padding(12)
            .background(Self.navy)
            .gesture(DragGesture().updating($dragging) { value, state, _ in
                state = value.translation
            }.onEnded { value in
                offset.width += value.translation.width
                offset.height += value.translation.height
            })

            Group {
                if showsHandwriting {
                    HandwritingCalculatorPad(onInsert: onInsert)
                } else {
                    ScientificKeypad(onInsert: onInsert)
                }
            }
            .padding(12)
        }
        .frame(width: 560)
        .background(LinearGradient(colors: [Self.deep, Self.navy], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
        .offset(x: offset.width + dragging.width, y: offset.height + dragging.height)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityIdentifier("calculator.panel")
    }

    private func tab(_ title: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isOn ? Color.white : Color.white.opacity(0.6))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Capsule().fill(isOn ? AnyShapeStyle(Vivid.blue.gradient) : AnyShapeStyle(Color.clear)))
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The scientific keys and display.
struct ScientificKeypad: View {
    let onInsert: (String) -> Void

    @AppStorage("calculator.angleMode") private var angleModeRaw = AngleMode.degrees.rawValue
    @State private var input = ""
    @State private var errorMessage: String?
    @State private var lastAnswer = 0.0
    @State private var lastLine: String?
    @State private var showsResult = false

    private var angleMode: AngleMode { AngleMode(rawValue: angleModeRaw) ?? .degrees }

    private enum Key: Hashable {
        case insert(String, String)
        case clear
        case backspace
        case evaluate

        var label: String {
            switch self {
            case .insert(let label, _): return label
            case .clear: return "AC"
            case .backspace: return "⌫"
            case .evaluate: return "="
            }
        }
    }

    private static func k(_ label: String, _ text: String? = nil) -> Key { .insert(label, text ?? label) }

    private static let rows: [[Key]] = [
        [k("("), k(")"), k("√", "sqrt("), k("^"), k("7"), k("8"), k("9"), k("÷")],
        [k("sin", "sin("), k("cos", "cos("), k("tan", "tan("), k("π"), k("4"), k("5"), k("6"), k("×")],
        [k("ln", "ln("), k("log", "log("), k("e"), k("x²", "^2"), k("1"), k("2"), k("3"), k("−")],
        [k("asin", "asin("), k("acos", "acos("), k("!"), k("%"), k("0"), k("."), k("Ans", "ans"), k("+")]
    ]

    private var preview: String? {
        guard !showsResult, !input.isEmpty,
              let value = try? MathExpression(input).evaluate(variables: ["ans": lastAnswer], angleMode: angleMode)
        else { return nil }
        return MathFormatter.format(value)
    }

    var body: some View {
        VStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 4) {
                TextField("Expression", text: $input)
                    .font(.system(size: 30, weight: .medium, design: .rounded))
                    .foregroundStyle(Color(red: 0.08, green: 0.14, blue: 0.30))
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.numbersAndPunctuation)
                    .onSubmit(evaluate)
                    .onChange(of: input) { _, _ in errorMessage = nil }
                    .accessibilityIdentifier("calculator.input")
                Group {
                    if let errorMessage {
                        Text(verbatim: errorMessage).foregroundStyle(Vivid.red)
                    } else if let preview {
                        Text(verbatim: "= " + preview).foregroundStyle(Color(red: 0.2, green: 0.3, blue: 0.5))
                    } else if let lastLine {
                        Text(verbatim: lastLine).foregroundStyle(Color(red: 0.2, green: 0.3, blue: 0.5))
                    } else {
                        Text(verbatim: " ")
                    }
                }
                .font(.subheadline)
                .accessibilityIdentifier("calculator.status")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.80, green: 0.90, blue: 0.99)))

            HStack(spacing: 8) {
                Picker("Angle unit", selection: $angleModeRaw) {
                    Text(verbatim: "DEG").tag(AngleMode.degrees.rawValue)
                    Text(verbatim: "RAD").tag(AngleMode.radians.rawValue)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
                Spacer()
                if let lastLine {
                    Button {
                        onInsert(lastLine)
                    } label: {
                        Label("Insert into Page", systemImage: "text.badge.plus")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Vivid.green.gradient))
                    }
                    .accessibilityIdentifier("calculator.insert")
                }
            }

            HStack(spacing: 6) {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(row, id: \.self) { key in keyButton(key, height: 50) }
                        }
                    }
                }
                VStack(spacing: 6) {
                    keyButton(.clear, height: 50)
                    keyButton(.backspace, height: 50)
                    keyButton(.evaluate, height: 106)
                }
                .frame(width: 64)
            }
        }
    }

    private func keyButton(_ key: Key, height: CGFloat) -> some View {
        Button {
            press(key)
        } label: {
            Text(verbatim: key.label)
                .font(.system(size: 18, weight: .medium, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color(for: key)))
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("key.\(key.label)")
    }

    private func color(for key: Key) -> Color {
        switch key {
        case .clear: return Color(red: 0.90, green: 0.38, blue: 0.24)
        case .backspace: return Color(red: 0.32, green: 0.40, blue: 0.58)
        case .evaluate: return Color(red: 0.20, green: 0.58, blue: 0.60)
        case .insert(let label, _):
            if Int(label) != nil || label == "." { return Color(red: 0.27, green: 0.35, blue: 0.53) }
            if ["+", "−", "×", "÷"].contains(label) { return Color(red: 0.30, green: 0.45, blue: 0.75) }
            return Color(red: 0.22, green: 0.29, blue: 0.45)
        }
    }

    private func press(_ key: Key) {
        switch key {
        case .insert(let label, let text):
            let isOperator = ["+", "−", "×", "÷", "^", "%", "!", "x²"].contains(label)
            if showsResult, !isOperator { input = "" }
            showsResult = false
            input += text
        case .backspace:
            showsResult = false
            if !input.isEmpty { input.removeLast() }
        case .clear:
            showsResult = false
            input = ""
            errorMessage = nil
        case .evaluate:
            evaluate()
        }
    }

    private func evaluate() {
        do {
            let value = try MathExpression(input).evaluate(variables: ["ans": lastAnswer], angleMode: angleMode)
            let result = MathFormatter.format(value)
            lastLine = input + " = " + result
            lastAnswer = value
            input = result
            showsResult = true
            errorMessage = nil
        } catch let error as MathError {
            errorMessage = mathErrorMessage(error)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Write a calculation by hand on the dark pad; it is read and worked out.
struct HandwritingCalculatorPad: View {
    let onInsert: (String) -> Void

    @State private var drawing = PKDrawing()
    @State private var expression = ""
    @State private var result: String?
    @State private var errorText: String?
    @State private var isReading = false

    var body: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                DarkPad(drawing: $drawing)
                    .frame(height: 260)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.20, green: 0.27, blue: 0.43)))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("handwriting.pad")
                VStack(spacing: 10) {
                    Button {
                        drawing = PKDrawing()
                        expression = ""
                        result = nil
                        errorText = nil
                    } label: {
                        Text(verbatim: "C")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(Circle().fill(Color.white.opacity(0.25)))
                    }
                    .accessibilityLabel("Clear")
                    Button(action: solve) {
                        Image(systemName: "equal")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 60, height: 60)
                            .background(Circle().fill(Vivid.orange.gradient))
                    }
                    .disabled(drawing.strokes.isEmpty || isReading)
                    .accessibilityLabel("Solve")
                    .accessibilityIdentifier("handwriting.solve")
                }
                .padding(12)
            }
            if isReading { ProgressView().tint(.white) }
            if !expression.isEmpty || result != nil {
                HStack {
                    TextField("Expression", text: $expression)
                        .font(.title3.monospaced())
                        .foregroundStyle(.white)
                        .onSubmit(calculate)
                        .accessibilityIdentifier("handwriting.expression")
                    if let result {
                        Text(verbatim: "= " + result)
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(Vivid.yellow)
                            .accessibilityIdentifier("handwriting.result")
                        Button {
                            onInsert(expression + " = " + result)
                        } label: {
                            Image(systemName: "text.badge.plus")
                                .foregroundStyle(.white)
                                .padding(8)
                                .background(Circle().fill(Vivid.green.gradient))
                        }
                        .accessibilityLabel("Insert into Page")
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.12)))
            }
            if let errorText {
                Text(verbatim: errorText).foregroundStyle(Vivid.yellow).font(.footnote)
            }
            Text("Write a sum such as 12 × 3 + 4, then tap =. Check what was read before trusting the answer.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private func solve() {
        isReading = true
        errorText = nil
        // Read the strokes as black ink on white, whatever colour they are shown in.
        var dark = drawing
        dark.strokes = dark.strokes.map { stroke in
            var copy = stroke
            copy.ink = PKInk(stroke.ink.inkType, color: .black)
            return copy
        }
        let bounds = dark.bounds.insetBy(dx: -20, dy: -20)
        let image = dark.image(from: bounds, scale: 3)
        let flattened = UIGraphicsImageRenderer(size: image.size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: image.size))
            image.draw(at: .zero)
        }
        Task {
            defer { isReading = false }
            do {
                let text = try await TextRecognizer.recognize(flattened)
                expression = HandwrittenMath.normalize(text)
                calculate()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func calculate() {
        do {
            let value = try MathExpression(expression).evaluate(angleMode: .degrees)
            result = MathFormatter.format(value)
            errorText = nil
        } catch {
            result = nil
            errorText = String(localized: "This could not be worked out. Correct the expression above and press Return.")
        }
    }
}

/// A PencilKit pad with white ink (any input).
private struct DarkPad: UIViewRepresentable {
    @Binding var drawing: PKDrawing

    func makeCoordinator() -> Coordinator { Coordinator(drawing: $drawing) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.monoline, color: .white, width: 4)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        // Light, so PencilKit shows the white ink as white (it inverts ink colours in dark mode).
        canvas.overrideUserInterfaceStyle = .light
        canvas.delegate = context.coordinator
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        if canvas.drawing != drawing { canvas.drawing = drawing }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var drawing: Binding<PKDrawing>
        init(drawing: Binding<PKDrawing>) { self.drawing = drawing }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            drawing.wrappedValue = canvasView.drawing
        }
    }
}
