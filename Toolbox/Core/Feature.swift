import SwiftUI

enum FeatureControl {
    case toggle(any ToggleFeature)
    case selection(any SelectionFeature)
}

/// A tool shown in the menu bar and settings. New tools implement this and get registered in `FeatureRegistry`.
@MainActor
protocol Feature: AnyObject, Observable {
    var control: FeatureControl { get }
    var id: String { get }
    var title: String { get }
    var systemImage: String { get }
    var tint: Color { get }
    /// Declaration only, shown on the Features page. Checking/granting lives in `Permissions`.
    var requiredPermissions: [Permission] { get }
}

@MainActor
protocol ToggleFeature: Feature {
    var isOn: Bool { get }
    /// Calling it with the current state must be harmless.
    func setOn(_ on: Bool)
    /// Shortcuts invert the current state, which may differ from the displayed value.
    func toggle()
    /// The menu closes itself before turning this on (e.g. the feature takes over the screen).
    var closesMenu: Bool { get }
}

protocol SelectionOption: Hashable {
    var title: String { get }
}

@MainActor
protocol SelectionFeature: Feature {
    associatedtype Option: SelectionOption
    var options: [Option] { get }
    var current: Option { get }
    /// Keep the picker closed while applying.
    var isApplying: Bool { get }
    func select(_ option: Option)
}

extension Feature {
    var requiredPermissions: [Permission] { [] }
}

extension SelectionFeature {
    var control: FeatureControl { .selection(self) }
}

extension ToggleFeature {
    var control: FeatureControl { .toggle(self) }
    var closesMenu: Bool { false }
    func toggle() { setOn(!isOn) }
}
