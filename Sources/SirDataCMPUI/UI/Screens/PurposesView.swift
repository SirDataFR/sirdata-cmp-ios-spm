import SwiftUI
import UIKit
import SirDataCMP

// NOTE: the historical `delaysContentTouches = false` ScrollView hack is
// deliberately GONE. Its rationale (content re-layout during UIKit's ~150ms
// touch hold, cancelling the held tap) died with the structure/toggles split:
// a consent tap now recomputes ~1ms of toggle values and republishes nothing
// that re-lays-out rows. With the hold disabled, the scroll pan recognizer
// could instead CANCEL a button's touch on micro-movement — observed in CI
// as intermittent first taps reaching no control at all (`tap 0` in the HUD,
// consistently on the first Mixed stack toggle). Standard UIKit arbitration
// is the correct behavior now. Do not reintroduce without HUD evidence.

/// Preferences screen: a unified "activities" list (TCF + Sirdata stacks, each
/// expanding to its nested purposes), then free purposes, special features and
/// an informational "support" section. Mirrors Android's `PurposesView` and the
/// web CMP `Purposes.jsx`.
///
/// Pure rendering: every row, list, count and toggle state comes pre-derived
/// from `uiState.purposesScreen` (built in `ConsentViewModel.refreshUiState()`
/// from the live selector snapshot). Expansion lives in `uiState.expandedIds`.
/// The view performs NO filtering, NO vendor computation and holds NO caches —
/// interactions are emitted as `ConsentIntent`s through the single `send`
/// funnel, and the screen re-renders from the one published state.
struct PurposesView: View {
    let uiState: ConsentUiState
    /// Live toggle values — the ONLY state a consent tap changes.
    let toggles: TogglesState
    let localize: Localize
    let send: (ConsentIntent) -> Void
    let onBack: () -> Void
    let onViewPartners: () -> Void
    let onAcceptAll: () -> Void
    let onRejectAll: () -> Void
    let onSave: () -> Void
    /// FRONT-1409 — the `ui:sites` click of the « voir les sites » link of Text2.
    var onUiClick: ((UserActionUi) -> Void)? = nil

    @Environment(\.cmpResolvedTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var showActivitiesHelp = false

    /// FRONT-1525, révision 2 (R2.3) — l'écran secondaire « Activités sans choix et méthodes de
    /// traitement », une vue de plus DANS cet écran : `currentScreen` reste `.purposes`, une septième
    /// valeur partirait dans la chaîne TC (champ `consentScreen`). Un `@State` de cette vue, donc il
    /// retombe à faux dès qu'on la quitte (partenaires, bandeau, fermeture) et à chaque ouverture. Ces
    /// navigations ne rapportent RIEN : aucune action `/user-action` ne les nomme, et
    /// `navigateReported` n'en est pas une.
    @State private var showsOtherProcessing = false
    /// The global frame of the secondary screen, for the edge swipe (`isEdgeSwipeBack`).
    @State private var otherProcessingFrame: CGRect = .zero
    /// R2.1-3, generalised by R4.1 — the announcement text last seen (nil before the first display):
    /// only a change is announced.
    @State private var announcedText: String? = nil
    /// R2.3 — VoiceOver focus: the title of the secondary screen on the way in, E1 on the way back.
    @AccessibilityFocusState private var focusedElement: OtherProcessingFocus?

    private enum OtherProcessingFocus: Hashable {
        case title
        case link
    }

    /// How long to wait before moving VoiceOver focus to an element that has just appeared, or just
    /// stopped being hidden: setting `AccessibilityFocusState` in the same update as the switch would
    /// target an element VoiceOver does not know yet. Not measured here (no simulator in this repo's
    /// container): to check on a device.
    private static let focusDelayNanoseconds: UInt64 = 350_000_000

    private var screen: PurposesScreenModel { uiState.purposesScreen }

    // Cookie wall workflow (COOKIEWALL_MODIFY): the PURPOSE_ONE screen shows
    // ONLY Purpose 1 with a toggle (web parity: togglePurposeOneShowing).
    // Section filtering for this mode is done in the ViewModel builder; the
    // view only adapts the footer.
    private var isPurposeOne: Bool { uiState.currentScreen == .purposeOne }

    var body: some View {
        VStack(spacing: 0) {
            // Révision 2 : depuis l'écran secondaire, le chevron de retour ramène aux activités. La
            // croix ne change pas.
            CmpTopBar(title: localize.getText(key: LocaleKey.detailsTitle.key), onBack: {
                if showsOtherProcessing { closeOtherProcessing() } else { onBack() }
            }) {
                // GAP-P06: Close button in Purposes header (web parity).
                // CNIL variant: closing saves consent. Otherwise: dismiss.
                let closeAction = uiState.isCnilVariant ? onSave : onBack
                Button(action: closeAction) {
                    Image(systemName: "xmark")
                        .foregroundColor(theme.title.opacity(0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localize.getText(key: LocaleKey.buttonsClose.key))
            }

            // R2.3 — la liste des activités reste montée, masquée, pendant l'écran secondaire : elle
            // réapparaît telle qu'on l'a laissée (défilement ; les lignes dépliées vivent déjà dans
            // `uiState.expandedIds`).
            ZStack(alignment: .top) {
                activitiesScroll
                    .opacity(showsOtherProcessing ? 0 : 1)
                    .allowsHitTesting(!showsOtherProcessing)
                    .accessibilityHidden(showsOtherProcessing)
                if showsOtherProcessing {
                    otherProcessingScroll
                }
            }

            footer
        }
        .background(theme.background.ignoresSafeArea())
        // R2.1-3, généralisée par R4.1 — chaque changement du texte annoncé s'annonce, jamais au premier
        // affichage : l'intitulé, puis toutes les lignes sous A0 et les seules lignes actives sous A1.
        .onAppear { announcedText = toggles.supportAnnouncement }
        .onChange(of: toggles.supportAnnouncement) { announceSupportChange(to: $0) }
    }

    private var activitiesScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                listRows
                // FRONT-1525 — le bas de l'écran, révision 2 : le bloc de soutien tel qu'il était
                // (intitulé A0 ou A1, ses lignes, A2), dans le cadre grisé sous A0, puis le bouton E1.
                // B, les finalités spéciales, C, le texte standard IAB, les fonctionnalités et D sont
                // sur l'écran secondaire. Les textes viennent de la structure, le choix, le cadre et
                // l'atténuation de `toggles` (miroir Swift de la règle partagée,
                // `SupportActivitiesMirror.swift`).
                supportSection
                Divider().padding(.vertical, 4)
                // Consent storage mention (web parity: ConsentStorageMention).
                // Web renders buildText(text, { maxAge: getDurationFromDays(...) });
                // resolve the `<maxAge/>` placeholder here so the cookie
                // max-age duration replaces the literal tag.
                Text(
                    localize.getText(key: uiState.consentStorageKey)
                        .replacingOccurrences(
                            of: "<maxAge/>",
                            with: getDurationFromDays(uiState.maxAgeDays, localize: localize)
                        )
                )
                    .font(.caption2)
                    .foregroundColor(theme.text.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                // GAP-07: Web parity (ProviderLogo) — hide watermark in white-label mode.
                if !uiState.whiteLabel {
                    SirDataWatermark().padding(.top, 8)
                }
            }
            .padding(.bottom, 12)
        }
    }

    /// The rows of the activities list, in their order. FRONT-1525, revision 3 (R3.3): with the group
    /// titles, the title of group 1 holds the header of the list, before all of its rows (same
    /// intertitle, same « ? » button, one legend), and group 2 follows group 1. A builder of its own, so
    /// that the list's `VStack` stays within the ten children a builder takes before iOS 17.
    @ViewBuilder
    private var listRows: some View {
        if screen.showsGroupTitles {
            activitiesHeader(screen.sitesAndAppsTitle)
        }
        // Web parity (Purposes.jsx): publisher standard/custom purposes
        // are rendered FIRST in the activities list, before stacks and
        // free purposes.
        ForEach(screen.publisherPurposeRows) { purposeRow($0) }
        activities
        ForEach(screen.freePurposeRows) { purposeRow($0) }
        ForEach(screen.specialFeatureRows) { purposeRow($0) }
        otherChannelsGroup
    }

    // MARK: - Row rendering

    private func purposeRow(_ model: PurposeRowModel) -> some View {
        PurposeRow(
            model: model,
            toggles: toggles,
            localizeText: { key in localize.getText(key: key) },
            expandedIds: uiState.expandedIds,
            send: send
        )
    }

    // MARK: - Header (partners pill, intro texts, policy link)

    private var header: some View {
        // FRONT-1540 — 12 entre le bouton, les deux textes et le lien (8 avant), et 16 sous le lien.
        VStack(alignment: .leading, spacing: 12) {
            // FRONT-1284 — parité web : `purposes/Text1.jsx:17` compte
            // `googleProviders.length` SANS condition. `disableTcf` n'apparaît nulle part
            // dans les tests de présence du web, donc le gater ici faisait disparaître le
            // bouton d'entrée aux partenaires dans une configuration où le web l'affiche.
            let hasNoPartner = uiState.vendors.isEmpty && uiState.sirdataVendors.isEmpty && uiState.googleProviders.isEmpty
            // Web parity (GAP-P13): View Partners button only shown when vendors are present.
            if !hasNoPartner {
                Button(action: onViewPartners) {
                    Text(localize.getText(key: LocaleKey.buttonsViewPartners.key))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(theme.main)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .overlay(
                            Capsule()
                                .stroke(theme.main, lineWidth: 1.5)
                        )
                        // Whole capsule (not just the glyphs) is tappable.
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            let text1Key = hasNoPartner ? LocaleKey.purposesText1NoPartner.key : LocaleKey.purposesText1.key
            Text(processPurposesText1(localize.getText(key: text1Key)))
                .font(.subheadline)
                .foregroundColor(theme.text.opacity(0.85))

            // GAP-05 / FRONT-1409: web parity (`purposes/Text2.jsx`) — every link of
            // Text2 opens its own target: `<hostnames>` the scope sites (GROUP),
            // `<websites>` the Consent Framework site with its `ui:sites` click
            // (PROVIDER). Vendors/purposes links have no target on this screen.
            let text2Segments = processPurposesText2Segments(localize.getText(key: LocaleKey.purposesText2.key))
            if !text2Segments.isEmpty {
                BannerTextView(
                    segments: text2Segments,
                    // Never read: the call is guarded by `!text2Segments.isEmpty`.
                    fallback: "",
                    theme: theme,
                    onNavigate: nil,
                    onUiClick: onUiClick,
                    localize: localize,
                    hostnames: uiState.hostnames
                )
            }

            if !uiState.privacyPolicyUrl.isEmpty, let url = URL(string: uiState.privacyPolicyUrl) {
                // Underline on the inner Text (iOS 13+); the View-level
                // .underline() requires iOS 16.
                Link(destination: url) {
                    Text(localize.getText(key: LocaleKey.accessOurPrivacyPolicy.key))
                        .font(.subheadline)
                        .underline()
                        .foregroundColor(theme.title)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }

    // MARK: - Activities (TCF + Sirdata stacks)

    @ViewBuilder
    private var activities: some View {
        // Révision 3 (R3.3) : avec les titres de groupe, l'en-tête est en tête de liste, au titre du
        // groupe 1 (`listRows`).
        if screen.showActivitiesHeader && !screen.showsGroupTitles {
            activitiesHeader(localize.getText(key: LocaleKey.ourActivities.key))
        }

        ForEach(screen.stackRows) { stackRow($0) }
    }

    /// The header of the activities list: its intertitle and the « ? » button that unfolds the legend of
    /// the four states. FRONT-1525, revision 3 (R3.3): with the group titles, the title of group 1 holds
    /// it, with the same button and the same, single legend.
    @ViewBuilder
    private func activitiesHeader(_ title: String) -> some View {
        HStack(spacing: 4) {
            sectionHeader(title)
            Button {
                showActivitiesHelp.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .foregroundColor(theme.main)
            }
            .padding(.trailing, 16)
            .accessibilityLabel(localize.getText(key: LocaleKey.purposesStack.key))
        }
        // Web parity (GAP-P15): Help shows the toggle state legend
        // (Rejected/Mixed/Accepted), matching HelpBox.jsx.
        if showActivitiesHelp {
            ToggleStateLegend()
        }
    }

    /// FRONT-1525, revision 3 (R3.3) — the group « Sur d'autres canaux », after group 1: its title, in the
    /// style of the header and without « ? », the sentence as running text, then its rows in their former
    /// relative order — the Sirdata stacks, then the Sirdata purposes shown on their own.
    @ViewBuilder
    private var otherChannelsGroup: some View {
        if screen.showsGroupTitles {
            // FRONT-1540 — 8 de plus au-dessus du titre : il se lit avec son groupe, pas avec la ligne d'avant.
            sectionHeader(screen.otherChannelsTitle)
                .padding(.top, 8)
            supportNote(screen.otherChannelsNote)
            ForEach(screen.otherChannelsStackRows) { stackRow($0) }
            ForEach(screen.otherChannelsPurposeRows) { purposeRow($0) }
        }
    }

    private func stackRow(_ stack: StackRowModel) -> some View {
        StackRow(
            model: stack,
            toggles: toggles,
            whatItMeansLabel: localize.getText(key: LocaleKey.purposesStack.key),
            localizeText: { key in localize.getText(key: key) },
            expandedIds: uiState.expandedIds,
            send: send
        )
    }

    // MARK: - Support section (informational, no main toggles)

    /// FRONT-1525 — the divider, the support block (heading A0/A1, its rows, A2) and, since revision 2,
    /// the E1 button, since revision 6 the sentence E3 and the E1 link. Under A0 the whole block sits in the
    /// greyed frame. The heading key, A2 and the frame are LIVE values (`toggles.supportActivities`), the
    /// texts are structure.
    @ViewBuilder
    private var supportSection: some View {
        let support = toggles.supportActivities
        if !screen.supportRows.isEmpty || !screen.otherProcessingLinkText.isEmpty {
            Divider().padding(.vertical, 8)
        }
        if !screen.supportRows.isEmpty {
            // Révision 3 (R3.2) — la même boîte sous A0 et sous A1 : le cadre grisé, puis le contour.
            GreyedFrame(box: SupportActivitiesState.supportBox(blockInactive: support.blockInactive),
                        colors: frameColors, outline: theme.frameOutline) {
                supportHeader(support.headingKey)
                ForEach(screen.supportRows) { purposeRow($0) }
                // A2, IN the box and after the rows, as on the web (`supportGroup`): the same call at the same
                // place in both states, empty under A0, so the box is never rebuilt. A2 only exists under A1,
                // under the outline: in the theme's colours.
                supportNote(support.showsWithdraw ? (screen.supportTexts[SupportActivitiesKey.withdraw] ?? "") : "")
            }
        }
        if !screen.otherProcessingLinkText.isEmpty {
            otherProcessingLink
        }
    }

    /// R2.4 — the two colours of the greyed frame for this theme, or nil: no frame, per-row dimming.
    private var frameColors: (background: Color, text: Color)? {
        guard let background = theme.frameBackground, let text = theme.frameText else { return nil }
        return (background, text)
    }

    /// R6.3 — E3 (empty when it is served empty), then the E1 link that opens the secondary screen, in place
    /// of the E1 button of revisions 2 to 5, right after the support block. The link follows the sentence on its
    /// own line, not inside the text: a link inside a `Text` (an `AttributedString` with an `OpenURLAction`) is not
    /// a view of its own, so VoiceOver focus cannot be moved to it, and it must come back to the link from the
    /// secondary screen (R2.3). The same rule on Android, whose Compose has no `LinkAnnotation`.
    ///
    /// The link keeps the button's semantics (it opens a view of the same window), in the style of the links of
    /// the banner text (`BannerTextView`): the theme's main colour, underlined. Its accessible name is its label.
    private var otherProcessingLink: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !screen.otherProcessingIntroText.isEmpty {
                Text(screen.otherProcessingIntroText)
                    .font(.subheadline)
                    .foregroundColor(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            Button(action: openOtherProcessing) {
                Text(screen.otherProcessingLinkText)
                    .font(.subheadline)
                    .underline()
                    .foregroundColor(theme.main)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    // The whole line (not just the glyphs) is tappable.
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .accessibilityFocused($focusedElement, equals: .link)
            .accessibilityIdentifier("cmp.purposes.otherProcessing")
        }
    }

    // MARK: - FRONT-1525, revision 2 : the secondary screen

    /// R2.2 — the secondary screen: the title E2, B and the special purposes, C, the IAB standard text and
    /// the features. Revision 4: C is followed by the list of the served special features (R4.3), and the
    /// features sit in a box that carries its state sentence at its head, D or F, in the greyed frame when
    /// everything is refused and in the neutral outline otherwise (R4.4); the IAB text stays out of the
    /// box. Revision 5 (R5.2): under F, G follows the rows of the box. Everything is read from `toggles`,
    /// so it follows every choice, even while this screen is shown.
    private var otherProcessingScroll: some View {
        let support = toggles.supportActivities
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                otherProcessingHeader
                if !screen.specialPurposeRows.isEmpty {
                    supportHeader(SupportActivitiesKey.specialPurposesRegardless)
                }
                ForEach(screen.specialPurposeRows) { purposeRow($0) }
                // C names special purpose 1: it follows the special purposes list. Revision 4 (R4.3): an
                // introduction, followed by the list of the served special features. Never in a frame.
                if !screen.specialFeaturesSecurityText.isEmpty {
                    supportNote(screen.specialFeaturesSecurityText)
                    specialFeatureNameList(screen.specialFeaturesSecurityNames)
                }
                // FRONT-1484 — TCF 2.4 : le texte standard des fonctionnalités précède la première
                // d'entre elles, et seulement s'il y en a une, au style d'intertitre (écart voulu au
                // web, cf. docs/claude/interfaces-android-et-ios.md). Jamais dans le cadre.
                if !screen.featureRows.isEmpty && !screen.featuresStandardText.isEmpty {
                    sectionHeader(screen.featuresStandardText)
                }
                if !screen.featureRows.isEmpty {
                    // Revision 4 (R4.4) — the same box in both states: the greyed frame when everything is
                    // refused, the neutral outline otherwise. Its state sentence at its head, D or F, where D
                    // used to follow the list.
                    GreyedFrame(box: SupportActivitiesState.featuresBox(featuresDimmed: support.featuresDimmed),
                                colors: frameColors, outline: theme.frameOutline) {
                        supportNote(screen.supportTexts[support.featuresStateKey] ?? "")
                        ForEach(screen.featureRows) { purposeRow($0) }
                        // Revision 5 (R5.2) — G, after the rows and under F only: the same call in both
                        // states, empty under D, like A2 in the block. Text, never announced. `<button/>`
                        // takes the label of this screen's footer reject button (`rejectAllLabel`), which
                        // refuses everything, saves and closes, whatever the workflow (`ConsentView.rejectAll`).
                        supportNote(SupportActivitiesState.featuresRejectAllHint(
                            template: screen.supportTexts[SupportActivitiesKey.featuresRejectAllHint] ?? "",
                            rejectLabel: rejectAllLabel,
                            featuresStateKey: support.featuresStateKey
                        ))
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { otherProcessingFrame = proxy.frame(in: .global) }
                    .onChange(of: proxy.frame(in: .global)) { otherProcessingFrame = $0 }
            }
        )
        // R2.3 — the back gestures of iOS: a swipe from the leading edge, and VoiceOver's escape
        // (two-finger scrub). Both return to the activities, without closing nor reporting anything.
        // On this layer only, which exists only while the secondary screen is shown: on the activities
        // screen, the escape gesture keeps dismissing the host's sheet.
        .simultaneousGesture(edgeSwipeBack)
        .accessibilityAction(.escape) { closeOtherProcessing() }
    }

    /// R2.3 — « voir les activités » (`LocaleKey.buttonsViewPurposes`) where « voir les partenaires »
    /// is on the activities screen, in the same style, then the title E2.
    private var otherProcessingHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: closeOtherProcessing) {
                Text(localize.getText(key: LocaleKey.buttonsViewPurposes.key))
                    .font(.caption.weight(.semibold))
                    .foregroundColor(theme.main)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .overlay(
                        Capsule()
                            .stroke(theme.main, lineWidth: 1.5)
                    )
                    // Whole capsule (not just the glyphs) is tappable.
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            let title = screen.supportTexts[SupportActivitiesKey.otherProcessingTitle] ?? ""
            if !title.isEmpty {
                Text(title)
                    .font(.headline)
                    .foregroundColor(theme.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focusedElement, equals: .title)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private var edgeSwipeBack: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global)
            .onEnded { value in
                if PurposesView.isEdgeSwipeBack(start: value.startLocation, translation: value.translation,
                                                frame: otherProcessingFrame,
                                                rightToLeft: layoutDirection == .rightToLeft) {
                    closeOtherProcessing()
                }
            }
    }

    /// Is this drag the back gesture of iOS: mostly horizontal, started at the LEADING edge of the
    /// screen and moving toward the trailing one? In GLOBAL coordinates, which the layout direction
    /// never mirrors: the leading edge is `minX`, or `maxX` in right-to-left.
    static func isEdgeSwipeBack(start: CGPoint, translation: CGSize, frame: CGRect, rightToLeft: Bool) -> Bool {
        let edgeWidth: CGFloat = 24
        let minimumDistance: CGFloat = 60
        guard abs(translation.width) > abs(translation.height) else { return false }
        if rightToLeft {
            return frame.maxX - start.x <= edgeWidth && -translation.width >= minimumDistance
        }
        return start.x - frame.minX <= edgeWidth && translation.width >= minimumDistance
    }

    private func openOtherProcessing() {
        showsOtherProcessing = true
        moveAccessibilityFocus(to: .title)
    }

    private func closeOtherProcessing() {
        showsOtherProcessing = false
        moveAccessibilityFocus(to: .link)
    }

    /// Same pattern as `ConsentLoadingView`'s delayed close button: a sleep, then the state change.
    private func moveAccessibilityFocus(to target: OtherProcessingFocus) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: PurposesView.focusDelayNanoseconds)
            focusedElement = target
        }
    }

    /// R2.1-3, generalised by R4.1 — announces every change of the announcement text
    /// (`toggles.supportAnnouncement`, `SupportActivitiesState.announcesChange`), not only the switch of the
    /// heading between A0 and A1: under A1, a row that becomes active joins the names. Politely: queued
    /// behind what VoiceOver is saying, never interrupting it.
    private func announceSupportChange(to text: String) {
        let previous = announcedText
        announcedText = text
        guard SupportActivitiesState.announcesChange(from: previous, to: text) else { return }
        let polite = NSAttributedString(string: text, attributes: [.accessibilitySpeechQueueAnnouncement: true])
        UIAccessibility.post(notification: .announcement, argument: polite)
    }

    /// An intertitle of the bottom of the screen (A0, A1, B), read by key from the structure.
    /// Nothing when the key is empty or the text is not served.
    @ViewBuilder
    private func supportHeader(_ key: String) -> some View {
        let text = screen.supportTexts[key] ?? ""
        if !text.isEmpty {
            sectionHeader(text)
        }
    }

    /// A sentence of the bottom of the screen (A2, C, D, F): `SupportNote`. Nothing when it is not served.
    @ViewBuilder
    private func supportNote(_ text: String) -> some View {
        if !text.isEmpty {
            SupportNote(text: text)
        }
    }

    /// R4.3 — the list after C: one bulleted line of text per served special feature, with no toggle and
    /// no expansion. SwiftUI has no simple list trait outside `List`, so each line is one VoiceOver
    /// element, its bullet included.
    @ViewBuilder
    private func specialFeatureNameList(_ names: [String]) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\u{2022}")
                        Text(name)
                    }
                    .font(.subheadline)
                    .foregroundColor(theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.leading, 24)
            .padding(.trailing, 16)
            .padding(.bottom, 8)
        }
    }

    // MARK: - Footer (T5/GAP-P14: web-parity order Reject / Accept / Save, equal weight Reject/Accept)

    /// The label of the footer's reject button, which G of the secondary screen repeats (revision 5, R5.2):
    /// one source for both, so G always names the button the screen shows.
    private var rejectAllLabel: String { localize.getText(key: LocaleKey.buttonsRejectAll.key) }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            // Purpose One screen (web parity): single "Accept cookies" button only
            if isPurposeOne {
                VStack(spacing: 10) {
                    ConsentButton(label: localize.getText(key: LocaleKey.buttonsAcceptCookies.key),
                                  action: {
                        send(.selectPurpose(1, true))
                        onSave()
                    }, style: .primary, isPrimary: true)
                        .frame(maxWidth: .infinity)
                }
                .padding(16)
            } else {
                // T5 (GAP-P14): Vertical button layout — Reject All, then Accept
                // All (same TONAL weight, so Reject is never demoted vs Accept),
                // then Save full width (web order: Reject / Accept / Save).
                VStack(spacing: 10) {
                    ConsentButton(label: rejectAllLabel, action: onRejectAll, style: .tonal)
                        .frame(maxWidth: .infinity)
                        // Stable, locale-independent hooks for UI tests / QA.
                        .accessibilityIdentifier("cmp.purposes.rejectAll")

                    ConsentButton(label: localize.getText(key: LocaleKey.buttonsAcceptAll.key), action: onAcceptAll, style: .tonal)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("cmp.purposes.acceptAll")

                    ConsentButton(label: localize.getText(key: LocaleKey.buttonsSave.key), action: onSave, style: .primary, isPrimary: true)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("cmp.purposes.save")
                }
                .padding(16)
            }
        }
        .background(theme.background)
    }

    // MARK: - Helpers

    private func sectionHeader(_ text: String) -> some View {
        SectionHeader(text: text)
    }

    // ─── Purposes screen intro texts (Web CMP parity) ─────────────────
    /// Web CMP purposes/Text1.jsx: `buildText(text)` — NO self-closing tags.
    /// Only conditional tags and classname tags are resolved.
    private func processPurposesText1(_ text: String) -> String {
        text
            .processConditionalTags(
                purposeIds: uiState.availablePurposeIds,
                sirdataPurposeIds: uiState.availableSirdataPurposeIds,
                specialFeatureIds: uiState.availableSpecialFeatureIds,
                hasLegitimateInterest: uiState.hasLegitimateInterest,
                hasCustomPurposes: uiState.hasCustomPurposes,
                hasUtiq: uiState.hasUtiq,
                sirdataStackIds: uiState.sirdataStackIds
            )
            .processClassnameTags(setChoicesStyle: uiState.choicesStyle)
    }

    /// GAP-05: Web parity — Text2.jsx hostnames links. Returns structured
    /// segments so the view can render HOSTNAMES segments as clickable links.
    private func processPurposesText2Segments(_ text: String) -> [(text: String, linkType: String?)] {
        let firstPass = text.processConditionalTags(
            purposeIds: uiState.availablePurposeIds,
            sirdataPurposeIds: uiState.availableSirdataPurposeIds,
            specialFeatureIds: uiState.availableSpecialFeatureIds,
            hasLegitimateInterest: uiState.hasLegitimateInterest,
            hasCustomPurposes: uiState.hasCustomPurposes,
            hasUtiq: uiState.hasUtiq,
            sirdataStackIds: uiState.sirdataStackIds
        )
        // Resolve only <scope/> and <maxAge/> — mirrors Web CMP purposes/Text2.jsx
        let scopeText = localize.getText(key: uiState.scopeTextKey)
        let withScope = firstPass.replacingOccurrences(of: "<scope/>", with: scopeText)
        let maxAgeText = getDurationFromDays(uiState.maxAgeDays, localize: localize)
        let withMaxAge = withScope.replacingOccurrences(of: "<maxAge/>", with: maxAgeText)
        return withMaxAge.processClassnameTagsStructured(setChoicesStyle: uiState.choicesStyle)
    }
}

/// An intertitle of the purposes screens, in the theme's main colour — or, since FRONT-1525 revision 2,
/// in the one colour of the greyed frame that contains it (the A0 heading): a view of its own so that
/// it reads `cmpFrameTextColor` where it is placed, not where it is built.
private struct SectionHeader: View {
    let text: String
    @Environment(\.cmpResolvedTheme) private var theme
    @Environment(\.cmpFrameTextColor) private var frameText

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundColor(frameText ?? theme.main)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            // FRONT-1435 — un intertitre, pas du texte en gras (RGAA 9.1).
            .accessibilityAddTraits(.isHeader)
    }
}

/// A sentence of the bottom of the screen (A2, C, D, F). It says the state in words (RGAA 3.1), so it
/// keeps the full text colour: a reduced opacity would take it under 4.5:1 with a pale theme. FRONT-1525,
/// revision 4 (R4.4): inside the greyed frame (D, at the head of the features box), the one colour of the
/// frame. A view of its own, like `SectionHeader`, so that it reads `cmpFrameTextColor` where it is placed.
private struct SupportNote: View {
    let text: String
    @Environment(\.cmpResolvedTheme) private var theme
    @Environment(\.cmpFrameTextColor) private var frameText

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundColor(frameText ?? theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
    }
}

/// FRONT-1525 — un groupe de lignes de l'écran des activités dans sa boîte (`box`, décidée par le miroir
/// de `SupportActivities`) : ses marges, sa bordure, aux coins du rayon du thème, et ce qu'elle peint. Le
/// « cadre grisé » de la révision 2 : le fond de `colors`, et sa couleur unique pour tout texte du contenu
/// (`cmpFrameTextColor`, lue par `PurposeRow` et `PurposeVendorList` ; jamais par les interrupteurs). Le
/// contour de la révision 3 : `outline`, sans fond, les textes gardant les couleurs du thème. Une couleur
/// qui ne se calcule pas (nil) ne se peint pas, et la boîte garde sa place. Miroir de `GreyedFrame` côté
/// Android.
private struct GreyedFrame<Content: View>: View {
    let box: ActivityBoxMirror
    let colors: (background: Color, text: Color)?
    let outline: Color?
    let content: () -> Content
    @Environment(\.cmpResolvedTheme) private var theme

    init(box: ActivityBoxMirror, colors: (background: Color, text: Color)?, outline: Color? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.box = box
        self.colors = colors
        self.outline = outline
        self.content = content
    }

    /// The SAME `VStack` carries the content in every case: only the values of its modifiers change. An
    /// `if` with two branches gave the content one identity per branch, so each A0↔A1 change rebuilt the
    /// whole block, the switch just toggled in the frame included, and VoiceOver lost its focus. The
    /// border is an overlay stroked inside the box, so it never moves the content; under A0 it is clear.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.vertical, box.verticalMargin)
        .background(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .fill(painted?.background ?? Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .strokeBorder(border ?? Color.clear, lineWidth: box.borderWidth)
        )
        .padding(.horizontal, box.horizontalMargin)
        .padding(.vertical, box.verticalMargin)
        .environment(\.cmpFrameTextColor, painted?.text)
    }

    /// The colours of the greyed frame, when the box paints it and the theme can compute them.
    private var painted: (background: Color, text: Color)? { box.paintsFrame ? colors : nil }

    /// The outline, when the box paints it and the theme can compute it.
    private var border: Color? { box.paintsOutline ? outline : nil }
}
