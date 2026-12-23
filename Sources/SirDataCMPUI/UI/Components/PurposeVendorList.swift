import SwiftUI

/// Shared, expandable partner (vendor) list rendered under a purpose.
///
/// Web CMP parity: `Purpose.jsx` -> `PurposeVendorsHeader` (chevron + label +
/// count + Toggle inside the header) followed by `PurposeVendors` (expandable
/// list). Mirrors Android's `PurposeVendorList`.
///
/// Stateless: expansion is read from the ViewModel-owned `expandedIds` under
/// the keys `"\(baseId)_consentVendors"` / `"\(baseId)_liVendors"`, and every
/// interaction is emitted as a `ConsentIntent` through `send`.
///
/// IMPORTANT — the caller MUST pass **already split** `consentVendors` and
/// `liVendors` lists. This view does NOT re-filter by `VendorSummary.status`
/// (the status string is localized, so literal comparisons never match).
struct PurposeVendorList: View {
    let consentVendors: [VendorSummary]
    let liVendors: [VendorSummary]
    /// Live toggle/acceptance values (vendor acceptance looked up by stateKey).
    let toggles: TogglesState
    /// Optional localize closure for partner-count labels. When nil, labels omitted.
    var localizeText: ((String) -> String)? = nil
    /// Count shown on the consent line (defaults to list size).
    var consentVendorCount: Int? = nil
    /// Count shown on the LI line (defaults to list size).
    var liVendorCount: Int? = nil
    /// Wording of the count lines — web parity: features and special purposes
    /// carry no consent, so they use "<count/> partners use this activity"
    /// instead of the consent phrasing (`Feature.jsx`, `SpecialPurpose.jsx`).
    var countWording: VendorCountWording = .legalBasis
    /// Consent-only toggle state (empty = no consent toggle).
    var consentToggleState: String = ""
    /// Intent emitted by the consent-only toggle (nil = no toggle shown).
    var consentToggleIntent: ConsentIntent? = nil
    /// LI-only toggle state (empty = no LI toggle).
    var liToggleState: String = ""
    /// Intent emitted by the LI-only toggle (nil = no toggle shown).
    var liToggleIntent: ConsentIntent? = nil
    /// Namespace for this list's expand keys (usually the owning row's id).
    let baseId: String
    let expandedIds: Set<String>
    let send: (ConsentIntent) -> Void
    /// FRONT-1525 — the count lines are dimmed with the row that carries them; never their toggles.
    var dimmed: Bool = false
    @Environment(\.cmpResolvedTheme) private var theme
    /// FRONT-1525, revision 2 — inside a greyed frame, every text, chevron and badge of the list takes
    /// the frame's one colour; the toggles keep theirs.
    @Environment(\.cmpFrameTextColor) private var frameText

    private var countColor: Color { frameText ?? (dimmed ? theme.dimmedSecondaryText : theme.text.opacity(0.7)) }

    private var resolvedConsentCount: Int { consentVendorCount ?? consentVendors.count }
    private var resolvedLICount: Int { liVendorCount ?? liVendors.count }
    private var consentExpandKey: String { "\(baseId)_consentVendors" }
    private var liExpandKey: String { "\(baseId)_liVendors" }
    private var isConsentExpanded: Bool { expandedIds.contains(consentExpandKey) }
    private var isLIExpanded: Bool { expandedIds.contains(liExpandKey) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Consent partner-count line (expandable) with optional toggle.
            let hasConsentToggle = !consentToggleState.isEmpty && consentToggleIntent != nil
            if resolvedConsentCount > 0 || hasConsentToggle, let localizeText {
                let base = countWording == .activityUse
                    ? "purposes.purposeVendorsWithCount"
                    : "purposes.partnersConsentWithCount"
                let label = localizeText(pluralized(base, count: resolvedConsentCount))
                    .replacingOccurrences(of: "{count}", with: "\(resolvedConsentCount)")
                    .replacingOccurrences(of: "<count/>", with: "\(resolvedConsentCount)")
                headerLine(label: label,
                           isExpandable: !consentVendors.isEmpty,
                           isExpanded: isConsentExpanded,
                           expandKey: consentExpandKey,
                           toggleState: hasConsentToggle ? consentToggleState : "",
                           toggleIntent: hasConsentToggle ? consentToggleIntent : nil,
                           // FRONT-1615 : VoiceOver lit pour nom la phrase affichée à côté, comme le
                           // web depuis FRONT-1576.
                           toggleAccessibilityName: label,
                           toggleIdentifier: "cmp.row.\(baseId).consentToggle")
            }

            // Consent vendor list (name + status + IAB badge)
            if isConsentExpanded && !consentVendors.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(consentVendors) { vendor in
                        vendorRow(vendor)
                    }
                }
                .padding(.leading, 8)
                .transition(.opacity)
            }

            // LI partner-count line (expandable) with optional toggle.
            let hasLIToggle = !liToggleState.isEmpty && liToggleIntent != nil
            if resolvedLICount > 0 || hasLIToggle, let localizeText {
                let label = localizeText(pluralized("purposes.partnersLIWithCount", count: resolvedLICount))
                    .replacingOccurrences(of: "{count}", with: "\(resolvedLICount)")
                    .replacingOccurrences(of: "<count/>", with: "\(resolvedLICount)")
                headerLine(label: label,
                           isExpandable: !liVendors.isEmpty,
                           isExpanded: isLIExpanded,
                           expandKey: liExpandKey,
                           toggleState: hasLIToggle ? liToggleState : "",
                           toggleIntent: hasLIToggle ? liToggleIntent : nil,
                           toggleAccessibilityName: label,
                           toggleIdentifier: "cmp.row.\(baseId).liToggle")
            }

            // LI vendor list (name + status + IAB badge)
            if isLIExpanded && !liVendors.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(liVendors) { vendor in
                        vendorRow(vendor)
                    }
                }
                .padding(.leading, 8)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Locale key for `count`, following the web's `getLocaleKey`: the plural
    /// form is used ONLY above 1, so count = 0 takes the singular key.
    private func pluralized(_ baseKey: String, count: Int) -> String {
        count > 1 ? "\(baseKey)_plural" : baseKey
    }

    /// FRONT-1615 (RGAA 11.4) : l'interrupteur, de largeur fixe, précède le libellé cliquable
    /// (chevron + phrase), qui épouse son contenu ; un Spacer sans geste les suit, et le reste
    /// de la ligne ne se touche pas. Parité web (`PurposeVendorsHeader`, FRONT-1612) et Android.
    @ViewBuilder
    private func headerLine(label: String, isExpandable: Bool, isExpanded: Bool,
                            expandKey: String, toggleState: String,
                            toggleIntent: ConsentIntent?, toggleAccessibilityName: String,
                            toggleIdentifier: String) -> some View {
        HStack(alignment: .center, spacing: ConsentToggle.labelGap) {
            if !toggleState.isEmpty, let toggleIntent {
                ConsentToggle(state: toggleState, onToggleChange: { _ in send(toggleIntent) },
                              accessibilityName: toggleAccessibilityName)
                    .fixedSize()
                    // Stable hook for UI tests / QA automation.
                    .accessibilityIdentifier(toggleIdentifier)
            }
            if isExpandable {
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundColor(frameText ?? theme.text.opacity(0.6))
                    Text(label)
                        .font(.caption)
                        .foregroundColor(countColor)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    send(.toggleExpand(expandKey))
                }
                Spacer(minLength: 0)
            } else {
                Text(label)
                    .font(.caption)
                    .foregroundColor(countColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// A single partner line: name (clickable link when policyUrl present) +
    /// optional acceptance status + optional IAB TCF badge.
    /// Web parity: PurposeVendors.jsx `<Link url={policyUrl}>{name}</Link>` +
    /// `withState` acceptance label. Mirrors Android's `VendorSummaryRow`.
    @ViewBuilder
    private func vendorRow(_ vendor: VendorSummary) -> some View {
        HStack(spacing: 6) {
            // GAP-P18: render name as clickable link when policyUrl is present
            if let policyUrl = vendor.policyUrl, let url = URL(string: policyUrl) {
                Link(destination: url) {
                    Text(vendor.name)
                        .font(.caption2)
                        .underline()
                        .foregroundColor(frameText ?? theme.main)
                        .lineLimit(1)
                }
            } else {
                Text(vendor.name)
                    .font(.caption2)
                    .foregroundColor(frameText ?? theme.text.opacity(0.6))
                    .lineLimit(1)
            }
            // GAP-P19: acceptance status text (web parity: PurposeVendors.jsx
            // withState) — live value looked up in TogglesState by stateKey.
            if let stateKey = vendor.stateKey, let acceptanceStatus = toggles.acceptance[stateKey] {
                Text(acceptanceStatus)
                    .font(.caption2)
                    .foregroundColor(frameText ?? theme.text.opacity(0.5))
            }
            if let badge = vendor.iabBadge {
                Text(badge)
                    .font(.caption2)
                    .foregroundColor(frameText ?? theme.text.opacity(0.5))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    // In a frame, no tinted background: the frame colour holds 4.5:1 on the frame only.
                    .background(frameText == nil ? theme.text.opacity(0.08) : Color.clear)
                    .cornerRadius(4)
            }
        }
    }
}
