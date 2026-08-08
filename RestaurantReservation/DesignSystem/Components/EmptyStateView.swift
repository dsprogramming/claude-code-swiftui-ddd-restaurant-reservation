import SwiftUI

/// Порожній стан: даних немає, і це нормально.
///
/// Два рядки, а не один: заголовок називає факт («Бронювань поки немає»), пояснення
/// підказує вихід («Оберіть ресторан на першій вкладці»). Порожній екран без другого рядка
/// виглядає як збій — користувач не бачить різниці між «нічого немає» і «не завантажилось».
///
/// Тон символа — `.neutral`: порожньо не є ані успіхом, ані помилкою.
///
/// Свідомо не будується на `ContentUnavailableView`, попри те, що той дає схожу розкладку
/// безкоштовно: його типографіка не проходить через `Typography`, тому два порожні стани —
/// системний і власний — розійшлися б у розмірах шрифту, а токен перестав би бути єдиним
/// джерелом правди про текст рівно там, де це найважче помітити.
struct EmptyStateView: View {
    /// Ім'я SF Symbol винесене з `body` не заради читабельності, а заради перевірності:
    /// неіснуючий символ не ловить ані компілятор, ані вартовий, а `Image(systemName:)`
    /// малює на його місці порожнє місце. Константа дає тесту, що це ім'я існує, за що взятись
    /// ([ADR-27](../../../docs/03-Architecture.md)).
    nonisolated static let symbolName = "tray"

    private let title: String
    private let message: String

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    var body: some View {
        Label {
            VStack(spacing: spacing.small) {
                Text(verbatim: title)
                    .font(typography.screenTitle)
                    .foregroundStyle(palette.primaryText)
                Text(verbatim: message)
                    .font(typography.body)
                    .foregroundStyle(palette.secondaryText)
            }
        } icon: {
            Image(systemName: Self.symbolName)
        }
        .labelStyle(.statePlaceholder(tone: .neutral))
        .padding(spacing.extraLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
/// Взірець для превʼю. Рядки літеральні — див. пояснення в `Card.swift`.
private struct EmptyStatePreviewSample: View {
    @Environment(\.palette) private var palette

    var body: some View {
        EmptyStateView(
            title: "Бронювань поки немає",
            message: "Оберіть ресторан на вкладці «Ресторани» — бронювання з'явиться тут."
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.screenBackground)
    }
}

#Preview("Порожній стан — світла тема") {
    EmptyStatePreviewSample()
}

#Preview("Порожній стан — темна тема") {
    EmptyStatePreviewSample()
        .preferredColorScheme(.dark)
}

#Preview("Порожній стан — accessibility3") {
    EmptyStatePreviewSample()
        .dynamicTypeSize(.accessibility3)
}
#endif
