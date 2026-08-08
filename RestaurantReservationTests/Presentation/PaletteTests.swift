import SwiftUI
import Testing
import UIKit
@testable import RestaurantReservation

/// Тон інформативний лише доти, доки відрізняється від інших тонів **двома** каналами.
///
/// Це правило [ADR-26](../../docs/03-Architecture.md), і воно з тих, що ламаються
/// безшумно: два тони з однаковим символом виглядають правильно на кольоровому екрані
/// й зливаються там, де кольору немає, — у відтінках сірого, при дальтонізмі,
/// у режимі Increase Contrast.
@Suite("Palette")
struct PaletteTests {
    @Test("символи тонів попарно різні")
    func symbolsAreDistinct() {
        let symbols = Tone.allCases.map { Palette.standard.style(for: $0).symbolName }

        #expect(Set(symbols).count == Tone.allCases.count)
    }

    /// Ім'я символа — рядок, тому помилку в ньому не ловить ані компілятор, ані вартовий:
    /// `Image(systemName:)` із неіснуючим іменем не падає, а малює порожнє місце.
    @Test("символ тону існує в SF Symbols", arguments: Tone.allCases)
    func symbolExists(tone: Tone) {
        #expect(UIImage(systemName: Palette.standard.style(for: tone).symbolName) != nil)
    }

    /// Порівнюються **розвʼязані** кольори, а не `Color`: динамічні кольори різняться
    /// значеннями лише після розвʼязання в конкретній схемі, і саме там може виявитись,
    /// що два різні системні кольори збіглися.
    ///
    /// Обидві схеми перевіряються окремо: збіг у темній не видно зі світлої.
    @Test("відтінки тонів попарно різні в кожній схемі", arguments: [ColorScheme.light, ColorScheme.dark])
    func tintsAreDistinct(scheme: ColorScheme) {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme

        let tones = Tone.allCases
        let tints = tones.map { Palette.standard.style(for: $0).tint.resolve(in: environment) }

        for (index, tone) in tones.enumerated() {
            for otherIndex in tones.indices.dropFirst(index + 1) {
                #expect(
                    tints[index] != tints[otherIndex],
                    "тони \(tone) і \(tones[otherIndex]) мають однаковий відтінок у схемі \(scheme)"
                )
            }
        }
    }

    /// Вичерпність `style(for:)` перевіряє компілятор, але лише доки вона написана
    /// через `switch`. Тест фіксує саму властивість: кожен тон має вигляд.
    @Test("кожен тон має вигляд", arguments: Tone.allCases)
    func everyToneHasStyle(tone: Tone) {
        let style = Palette.standard.style(for: tone)

        #expect(style.symbolName.isEmpty == false)
    }

    /// Символи станів живуть не в `Palette`, а у своїх компонентах, тому під перевірку
    /// існування вони не потрапляли б разом із тонами — і правило застосовувалось би
    /// до чотирьох імен із шести.
    ///
    /// Дірку знайшла незалежна перевірка Definition of Done: клас дефекту той самий,
    /// що й для тонів, а захисту не було саме там, де символ обраний найпізніше.
    @Test(
        "символи порожнього стану й стану помилки існують у SF Symbols",
        arguments: [EmptyStateView.symbolName, ErrorStateView.symbolName]
    )
    func stateSymbolExists(symbolName: String) {
        #expect(UIImage(systemName: symbolName) != nil)
    }
}
