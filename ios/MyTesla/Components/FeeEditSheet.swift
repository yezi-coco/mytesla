import SwiftUI

struct FeeEditSheet: View {
    let title: String
    let subtitle: String?
    let initialAmount: Double
    let presets: [Double]
    var helperText: String? = nil
    let onSave: (Double) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var textValue: String = ""
    @State private var isSaving: Bool = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.textSecondary)
                }

                HStack(spacing: 8) {
                    Text("¥")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)
                    TextField("0.00", text: $textValue)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(AppTheme.metricBoxBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if !presets.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(presets, id: \.self) { val in
                            Button {
                                textValue = val == 0 ? "0" : String(format: "%.0f", val)
                            } label: {
                                Text(val == 0 ? "免费" : String(format: "¥%.0f", val))
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(parsedAmount == val ? .white : AppTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(parsedAmount == val ? AppTheme.blue : AppTheme.metricBoxBackground)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let helperText {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                        Text(helperText)
                            .font(.system(size: 12))
                    }
                    .foregroundStyle(AppTheme.textSecondary)
                }

                Spacer()
            }
            .padding(20)
            .background(Color.white)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task {
                            isSaving = true
                            await onSave(parsedAmount)
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
        .onAppear {
            textValue = initialAmount <= 0 ? "" : String(format: "%.2f", initialAmount)
        }
    }

    private var parsedAmount: Double {
        max(0, Double(textValue.trimmingCharacters(in: .whitespaces)) ?? 0)
    }
}
