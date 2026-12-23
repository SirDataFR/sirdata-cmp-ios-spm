import SwiftUI

/// A single purpose row with name, expandable description and consent toggle.
///
/// Stateless renderer of tap-immutable STRUCTURE (`PurposeRowModel`):
/// - live toggle values come from `toggles` (looked up by `model.id`),
/// - expansion comes from `expandedIds` (key = `model.id`),
/// - interactions are emitted as `ConsentIntent`s through `send`.
/// A row without `toggleIntent` is informational (support section, special
/// purposes, features). Mirrors Android's `PurposeRow`.
///
/// FRONT-1525 — a row whose id is in `toggles.dimmed` has its TEXTS dimmed (name, description,
/// examples link, partner counts), at 4.5:1 at least (`ResolvedTheme.dimmed*`). Never its
/// toggles: the row stays expandable and its choices stay possible. Inside a greyed frame
/// (revision 2, `cmpFrameTextColor`), ALL its texts and chevrons take the frame's one colour,
/// dimmed or not; its toggles keep theirs.
///
/// FRONT-1525, revision 4 (R4.1) — a row whose id is in `toggles.inactiveNoteIds` shows its note R
/// (`model.inactiveNote`) just under its name, so even when collapsed: running text at the size of the
/// description, dimmed like the name, outside the combined expand element so that VoiceOver reads it on
/// its own, after the name.
struct PurposeRow: View {
    let model: PurposeRowModel
    let toggles: TogglesState
    /// Optional localize closure for labels and illustration text.
    var localizeText: ((String) -> String)? = nil
    let expandedIds: Set<String>
    let send: (ConsentIntent) -> Void

    @State private var showIllustration = false
    @Environment(\.cmpResolvedTheme) private var theme
    /// FRONT-1525, revision 2 — the colour of the greyed frame containing this row, if any.
    @Environment(\.cmpFrameTextColor) private var frameText

    private var isExpanded: Bool { expandedIds.contains(model.id) }
    private var isDimmed: Bool { toggles.dimmed.contains(model.id) }
    /// R4.1 — the note R, or an empty string: not on this row, or not served.
    private var inactiveNote: String { toggles.inactiveNoteIds.contains(model.id) ? model.inactiveNote : "" }
    private var consentToggleState: String {
        model.consentToggleIntent != nil ? (toggles.consent[model.id] ?? "") : ""
    }
    private var liToggleState: String {
        model.liToggleIntent != nil ? (toggles.li[model.id] ?? "") : ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: ConsentToggle.labelGap) {
                // FRONT-1615 (RGAA 11.4) : l'interrupteur, de largeur fixe, précède le libellé cliquable
                // (chevron + nom), qui épouse son contenu ; un Spacer sans geste les suit, et le reste
                // de la ligne ne se touche pas. Parité web (FRONT-1612) et Android ; VoiceOver lit la
                // ligne dans cet ordre.
                if let toggleIntent = model.toggleIntent, !model.hideMainToggle {
                    ConsentToggle(state: toggles.row[model.id] ?? ToggleState.off,
                                  onToggleChange: { _ in send(toggleIntent) },
                                  accessibilityName: model.name)
                        .fixedSize()
                        .accessibilityIdentifier("cmp.row.\(model.id).toggle")
                }
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundColor(frameText ?? theme.text.opacity(0.5))
                    Text(model.name)
                        .font(.body.weight(.medium))
                        .foregroundColor(frameText ?? (isDimmed ? theme.dimmedText : theme.text))
                        .lineLimit(isExpanded ? nil : 2)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    send(.toggleExpand(model.id))
                }
                // Stable hooks for UI tests / QA automation.
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("cmp.row.\(model.id).expand")
                Spacer(minLength: 0)
            }

            // R4.1 — the description's font, as on the web where the note inherits the row's size; closer
            // to its name than to what follows it.
            if !inactiveNote.isEmpty {
                Text(inactiveNote)
                    .font(.subheadline)
                    .foregroundColor(frameText ?? (isDimmed ? theme.dimmedText : theme.text))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                    .padding(.bottom, 6)
            }

            if isExpanded {
                expandedContent
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("cmp.row.\(model.id).description")
            }

            Divider()
                .padding(.top, 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var descriptionColor: Color {
        frameText ?? (isDimmed ? theme.dimmedSecondaryText : theme.text.opacity(0.7))
    }

    private var expandedContent: some View {
                VStack(alignment: .leading, spacing: 6) {
                    if #available(iOS 15, *), let attr = model.description.htmlToAttributedString {
                        Text(attr)
                            .font(.subheadline)
                            .foregroundColor(descriptionColor)
                            .padding(.top, 4)
                    } else {
                        Text(model.description.strippedMarkup)
                            .font(.subheadline)
                            .foregroundColor(descriptionColor)
                            .padding(.top, 4)
                    }

                    // Examples button — opens in-app popup (web parity: PlusBox)
                    let illustrationText = (localizeText?("\(model.labelKey).illustrationText") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !model.labelKey.isEmpty && !illustrationText.isEmpty {
                        Button {
                            showIllustration = true
                        } label: {
                            Text(localizeText?("examples") ?? "Examples")
                                .font(.caption)
                                .underline()
                                .foregroundColor(frameText ?? (isDimmed ? theme.dimmedMain : theme.main))
                        }
                        .sheet(isPresented: $showIllustration) {
                            IllustrationPopup(
                                title: localizeText?("illustrations.title") ?? "Examples",
                                content: localizeText?("\(model.labelKey).illustrationText") ?? "",
                                onClose: { showIllustration = false }
                            )
                            .cmpPresentationDetents()
                        }
                    }

                    // GAP-P04: Publisher standard-purpose legal-basis block (web
                    // parity: Purpose.jsx:69-82 `mBasis`).
                    if model.hasStandardPurpose, let localizeText {
                        let hasConsentBasis = !consentToggleState.isEmpty
                        let hasLIBasis = !liToggleState.isEmpty
                        let showStdToggle = hasConsentBasis || hasLIBasis || model.hideMainToggle
                        let publisherLabel = localizeText(model.standardPurposeIsLI ? "purposes.publisherLegitimateInterest" : "purposes.publisherConsent")
                        // FRONT-1615 : l'interrupteur précède la phrase, comme sur le web (FRONT-1612).
                        HStack(alignment: .center, spacing: ConsentToggle.labelGap) {
                            if showStdToggle, let stdIntent = model.standardPurposeToggleIntent {
                                ConsentToggle(state: toggles.standard[model.id] ?? ToggleState.off,
                                              onToggleChange: { _ in send(stdIntent) },
                                              // FRONT-1615 : VoiceOver lit pour nom la phrase affichée à côté,
                                              // comme le web depuis FRONT-1576.
                                              accessibilityName: publisherLabel)
                            }
                            Text(publisherLabel)
                                .font(.caption)
                                .foregroundColor(frameText ?? theme.text.opacity(0.7))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.top, 8)
                    }

                    // Web parity (Purpose.jsx): a sub-toggle for one legal basis
                    // is only shown when the purpose also carries a standard TCF
                    // purpose, the other legal basis, or the main toggle is hidden.
                    let hasConsent = !consentToggleState.isEmpty
                    let hasLI = !liToggleState.isEmpty
                    let showConsentToggle = hasConsent && (model.hasStandardPurpose || hasLI || model.hideMainToggle)
                    let showLIToggle = hasLI && (model.hasStandardPurpose || hasConsent || model.hideMainToggle)

                    // Publisher legal-basis label (web parity: CustomPurpose.jsx).
                    if !model.legalBasisLabel.isEmpty {
                        Text(model.legalBasisLabel)
                            .font(.caption2)
                            .foregroundColor(frameText ?? theme.text.opacity(0.7))
                            .padding(.top, 8)
                    }

                    // Expandable partner (vendor) list per legal basis with
                    // toggles inside the headers (web parity: PurposeVendorsHeader
                    // + PurposeVendors).
                    if !model.consentVendors.isEmpty || !model.liVendors.isEmpty || showConsentToggle || showLIToggle {
                        PurposeVendorList(
                            consentVendors: model.consentVendors,
                            liVendors: model.liVendors,
                            toggles: toggles,
                            localizeText: localizeText,
                            consentVendorCount: model.consentVendorCount,
                            liVendorCount: model.liVendorCount,
                            countWording: model.vendorCountWording,
                            consentToggleState: showConsentToggle ? consentToggleState : "",
                            consentToggleIntent: showConsentToggle ? model.consentToggleIntent : nil,
                            liToggleState: showLIToggle ? liToggleState : "",
                            liToggleIntent: showLIToggle ? model.liToggleIntent : nil,
                            baseId: model.id,
                            expandedIds: expandedIds,
                            send: send,
                            dimmed: isDimmed
                        )
                        .padding(.top, 4)
                    }
                }
                .transition(.opacity)
    }
}
