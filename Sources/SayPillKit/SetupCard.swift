import SwiftUI

/// What macOS has to allow, in the same words for the setup and the settings.
struct NeededPermission: Identifiable {
    enum Kind { case microphone, key, typing, allApps, screen }
    let id: Kind, icon: String
    let name: LocalizedStringResource, why: LocalizedStringResource
    /// What to do, shown only until it is allowed.
    var how: LocalizedStringResource?
    let ok: Bool, ask: () -> Void, stop: () -> Void
    /// The button. macOS sometimes needs SayPill to start again after it has allowed something.
    var button: LocalizedStringResource = "Allow…"
}

extension DictationController {
    private static var turnOn: LocalizedStringResource { "Click `Allow…`. In the list that opens, turn on the switch next to SayPill. If your Mac offers to quit and reopen SayPill, accept it." }
    /// Without these, SayPill can't dictate. In the order in which people should allow them.
    var neededPermissions: [NeededPermission] {
        let microphone = NeededPermission(id: .microphone, icon: "mic.fill", name: "Microphone", why: "Lets SayPill hear you while you dictate. Your voice is never saved.", ok: micAllowed, ask: askForMicrophone, stop: stopMicrophone)
        guard InputSource.isAvailable else {
            return [microphone, NeededPermission(id: .allApps, icon: "keyboard.fill", name: "Access to all apps", why: "Lets SayPill notice the dictation key and paste your text into any app.", ok: fullAccess, ask: askForAppsOrOpenSettings, stop: giveUpOldAccess).afterRestart(.apps, self)]
        }
        return [microphone,
                NeededPermission(id: .key, icon: "keyboard.fill", name: "Dictation key", why: "Lets SayPill notice when you press `\(settings.trigger.label)`.", how: Self.turnOn, ok: keysAllowed, ask: askForKeys, stop: stopKeys).afterRestart(.keys, self),
                NeededPermission(id: .typing, icon: "character.cursor.ibeam", name: "Typing into your apps", why: "Lets SayPill put your words where your cursor is.", how: "Click `Allow…`, then allow it again when your Mac asks. Your Mac warns that the developer could see what you type. It says that about every app of this kind. SayPill never saves or sends what you type.", ok: inputAdded, ask: askToType, stop: stopTyping)]
    }
    func screenPermission(_ why: LocalizedStringResource) -> NeededPermission {
        NeededPermission(id: .screen, icon: "rectangle.dashed.badge.record", name: "Screen Recording", why: why, how: Self.turnOn, ok: screenAllowed, ask: askForScreen, stop: stopScreen).afterRestart(.screen, self)
    }
}

private extension NeededPermission {
    @MainActor func afterRestart(_ right: Right, _ controller: DictationController) -> NeededPermission {
        guard !ok, controller.allowedAfterRestart.contains(right) else { return self }
        return NeededPermission(id: id, icon: icon, name: name, why: why, how: "Your Mac has allowed this. SayPill only has to open again to notice it.", ok: false, ask: controller.restart, stop: stop, button: "Reopen SayPill")
    }
}

/// One thing in the setup. What comes next is coloured and has the big button, so that nobody overlooks it.
struct SetupCard<Control: View, More: View>: View {
    enum State { case done, next, later }
    let icon: String, title: Text
    var why: LocalizedStringResource?, how: LocalizedStringResource?
    let state: State
    @ViewBuilder var control: Control
    @ViewBuilder var more: More

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: state == .done ? "checkmark" : icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 38, height: 38)
                    .background(Circle().fill(state == .done ? AnyShapeStyle(.green) : AnyShapeStyle(LanguageTag.color.opacity(state == .next ? 1 : 0.45)))).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    title.font(.system(size: 15, weight: .semibold))
                    if let why { keyText(why, size: 12).font(.system(size: 12)).foregroundStyle(.secondary) }
                    if state == .next, let how { keyText(how, size: 12.5).font(.system(size: 12.5)).padding(.top, 3) }
                }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                control
            }
            more
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(state == .next ? LanguageTag.color.opacity(0.12) : .primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(state == .next ? LanguageTag.color : .clear, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
    }
}
extension SetupCard where More == EmptyView {
    init(icon: String, title: Text, why: LocalizedStringResource? = nil, how: LocalizedStringResource? = nil, state: State, @ViewBuilder control: () -> Control) {
        self.init(icon: icon, title: title, why: why, how: how, state: state, control: control, more: { EmptyView() })
    }
}

/// The one button that matters on a page.
struct BigButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 9)
            .background(Capsule().fill(LanguageTag.color)).opacity(configuration.isPressed ? 0.75 : 1).contentShape(Capsule())
    }
}

struct PermissionCard<More: View>: View {
    let permission: NeededPermission, isNext: Bool
    @ViewBuilder var more: More
    var body: some View {
        SetupCard(icon: permission.icon, title: Text(permission.name), why: permission.why, how: permission.how, state: permission.ok ? .done : isNext ? .next : .later, control: {
            if permission.ok { Text("Allowed").font(.system(size: 13, weight: .semibold)).foregroundStyle(.green) }
            else if isNext { Button(action: permission.ask) { Text(permission.button) }.buttonStyle(BigButton()) }
            else { Button(action: permission.ask) { Text(permission.button) }.controlSize(.large) }
        }, more: { more })
    }
}
extension PermissionCard where More == EmptyView { init(permission: NeededPermission, isNext: Bool) { self.init(permission: permission, isNext: isNext, more: { EmptyView() }) } }

/// A switch that decides about a whole page, right below its title.
struct SwitchCard: View {
    let icon: String, title: LocalizedStringResource, why: LocalizedStringResource
    @Binding var isOn: Bool
    var body: some View {
        SetupCard(icon: icon, title: Text(title), why: why, state: isOn ? .done : .next) {
            Toggle(isOn: $isOn) { Text(title) }.labelsHidden().toggleStyle(.switch).controlSize(.large).tint(.green)
        }
    }
}
