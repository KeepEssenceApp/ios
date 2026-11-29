import SwiftUI
import KeepCore

/// The reading size of everything under this view: the scale the text is drawn at, and the keys that
/// change it on a hardware keyboard. ⌘+ makes the text larger (⌘= too, because the plus sign needs ⇧ on
/// the common keyboards), ⌘− makes it smaller, ⌘0 puts it back.
///
/// The keys are keyboard shortcuts of buttons nobody sees, so they are key commands of the page itself
/// and not items of a menu: a Mac that runs this iPhone app does not list them in its menu bar, and a
/// phone without a keyboard cannot press them. The page under a sheet gets no keys while the sheet is
/// up, so every sheet carries them too (`keepSheet`); a system dialog or menu on top takes none.
private struct ReadingSize: ViewModifier {
    @ObservedObject var model: AppModel

    func body(content: Content) -> some View {
        content
            .environment(\.readingScale, model.readingScale)
            .background {
                ZStack {
                    ForEach(Array(ReadingScale.shortcuts.enumerated()), id: \.offset) { _, key in
                        Button("") { model.changeReadingScale(key.change) }
                            .keyboardShortcut(KeyEquivalent(Character(key.input)), modifiers: key.shift ? [.command, .shift] : .command)
                    }
                }
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            }
    }
}

private struct KeepSheet<Item: Identifiable, Sheet: View>: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    @ViewBuilder let sheet: (Item) -> Sheet

    func body(content: Content) -> some View {
        content.sheet(item: $item, onDismiss: onDismiss) { sheet($0).readingSize(model).environmentObject(model) }
    }
}

private struct KeepSheetWhen<Sheet: View>: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @Binding var isPresented: Bool
    @ViewBuilder let sheet: () -> Sheet

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) { sheet().readingSize(model).environmentObject(model) }
    }
}

extension View {
    /// The root of the app, and of every sheet: the reading scale and its keys.
    func readingSize(_ model: AppModel) -> some View { modifier(ReadingSize(model: model)) }

    /// A sheet of this app. It is what `sheet` is, with the reading size and its keys inside: a view
    /// in App/ presents a sheet this way and no other (ReadingSizeTests reads the sources).
    func keepSheet<Item: Identifiable, Sheet: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                    @ViewBuilder content: @escaping (Item) -> Sheet) -> some View {
        modifier(KeepSheet(item: item, onDismiss: onDismiss, sheet: content))
    }

    func keepSheet<Sheet: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Sheet) -> some View {
        modifier(KeepSheetWhen(isPresented: isPresented, sheet: content))
    }
}
