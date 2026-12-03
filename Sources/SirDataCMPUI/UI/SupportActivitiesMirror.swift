import Foundation

// MARK: - FRONT-1525 : le bas de l'écran des activités, recopié en Swift
//
// La règle vit en Kotlin partagé (`SupportActivities`, `shared/src/commonMain/kotlin/com/sirdata/
// cmp/localize/SupportActivities.kt`) : c'est elle qu'Android appelle, et elle que `commonTest`
// épingle. Elle est RECOPIÉE ici, délibérément : le ticket tient en une PR par dépôt, et le Swift
// du paquet ne nomme jamais un symbole Kotlin ajouté dans la même PR — le binaire committé ne le
// porte qu'après sa régénération au merge, et aucun client SPM ne compilerait d'ici là (règle
// FRONT-1274, gardée par `scripts/check-ios-abi.sh --consumers`). Même patron que
// `ConsentSnapshot.swift` et le miroir de `getTextDirection`.
//
// Ce qui garde les deux copies alignées : chaque fonction ci-dessous cite celle qu'elle recopie,
// avec ses noms, ses entrées et ses branches dans le même ordre, et les treize clés n'existent ici
// qu'à UN endroit (`SupportActivitiesKey`). À faire converger sur le Kotlin dès qu'une PR part d'un
// binaire qui porte `SupportActivities` : c'est alors un remplacement de ce fichier par des appels.

/// Les treize clés de FRONT-1525, écrites en littéral à CET endroit seulement : `LocaleKey` ne les
/// porte pas dans le binaire committé. Valeurs identiques à `LocaleKey.PURPOSES_SUPPORT_ACTIVITIES_*`
/// & co. ; repasser par `LocaleKey` dès le binaire régénéré.
enum SupportActivitiesKey {
    /// A0 — l'intitulé du bloc tant qu'aucune de ses lignes n'est consentie.
    static let ifConsent = "purposes.supportActivitiesIfConsent"
    /// A1 — l'intitulé du bloc dès qu'une de ses lignes est consentie.
    static let consented = "purposes.supportActivitiesConsented"
    /// A2 — juste après les lignes du bloc, sous A1 seulement.
    static let withdraw = "purposes.supportActivitiesWithdraw"
    /// C — les fonctionnalités soumises à acceptation et la sécurité (`<purpose/>`).
    static let specialFeaturesSecurity = "purposes.specialFeaturesSecurity"
    /// B — introduit les finalités spéciales.
    static let specialPurposesRegardless = "purposes.specialPurposesRegardless"
    /// D — après les fonctionnalités, quand tout est refusé.
    static let featuresAllRefused = "purposes.featuresAllRefused"
    /// B′ — introduit les finalités spéciales d'un partenaire, sur sa fiche.
    static let vendorSpecialPurposesRegardless = "vendors.specialPurposesRegardless"
    /// E1 (révision 2) — le bouton qui ouvre l'écran secondaire, sous le bloc de soutien ; un lien depuis la révision 6.
    static let otherProcessingLink = "purposes.otherProcessingLink"
    /// E3 (révision 6) — la phrase que suit le lien E1.
    static let otherProcessingIntro = "purposes.otherProcessingIntro"
    /// E2 (révision 2) — le titre de l'écran secondaire.
    static let otherProcessingTitle = "purposes.otherProcessingTitle"
    /// R (révision 4) — la note d'une ligne inactive du bloc, sous l'intitulé A1, juste sous son nom.
    static let supportRowInactive = "purposes.supportRowInactive"
    /// F (révision 4) — la phrase d'état en tête de la boîte des fonctionnalités, hors « tout refusé ».
    static let featuresActive = "purposes.featuresActive"
    /// G (révision 5) — sous les lignes de la boîte des fonctionnalités, sous F seulement : comment les bloquer.
    static let featuresRejectAllHint = "purposes.featuresRejectAllHint"
    /// La balise de C, remplacée par le nom de la finalité spéciale 1.
    static let purposeTag = "<purpose/>"
    /// La balise de G, remplacée par le libellé du bouton de refus que l'écran affiche.
    static let buttonTag = "<button/>"
}

/// Miroir de `SupportActivitiesSelection` : ce que la sélection VIVE dit au bas de l'écran.
struct SupportSelectionMirror: Equatable {
    /// P — le consentement des PARTENAIRES à la finalité 1 (le canal éditeur ne compte pas).
    var purpose1Consented = false
    /// S2 — l'opt-in à la fonctionnalité spéciale 2.
    var specialFeature2OptedIn = false
    /// Aucun consentement et aucun intérêt légitime non opposé, sur aucune activité de l'écran.
    var everythingRefused = false
}

/// Miroir de `ActivityBox` (révision 3, R3.2) : la boîte d'un groupe de lignes de l'écran des activités,
/// que `GreyedFrame` dessine telle quelle. Ses marges en points, la largeur de sa bordure, et ce qu'elle
/// peint ; son rayon est celui du thème. Une couleur que le thème ne permet pas de calculer ne se peint
/// pas, et la boîte garde sa place.
struct ActivityBoxMirror: Equatable {
    /// La marge à gauche et à droite de la boîte.
    var horizontalMargin: CGFloat = 0
    /// La marge au-dessus et au-dessous de la boîte, et la même entre son bord et son contenu.
    var verticalMargin: CGFloat = 0
    var borderWidth: CGFloat = 0
    /// Le fond du cadre grisé, et la couleur unique de tout texte qu'il contient (`ResolvedTheme.frame`).
    var paintsFrame = false
    /// Le contour neutre, sans fond, les textes gardant les couleurs du thème (`ResolvedTheme.outline`).
    var paintsOutline = false
}

/// Miroir de `SupportActivitiesDisplay` : le bas de l'écran, prêt à peindre. Une valeur VIVE, rangée
/// dans `TogglesState` ; l'atténuation ne touche que les textes d'une ligne, jamais ses interrupteurs.
struct SupportActivitiesState: Equatable {
    /// A0 ou A1, ou une chaîne vide quand le bloc n'a aucune ligne.
    var headingKey = ""
    var showsWithdraw = false
    /// Révision 2 — le bloc entier est inactif (intitulé A0) : la vue le pose dans le cadre grisé.
    var blockInactive = false
    var purpose1Dimmed = false
    var specialFeature2Dimmed = false
    /// Révision 4 (R4.1) — la ligne porte la note R : sous A1 seulement, affichée et inactive.
    var purpose1InactiveNote = false
    var specialFeature2InactiveNote = false
    /// Révision 4 (R4.1) — l'annonce nomme la ligne : toute ligne affichée sous A0, une ligne active sous A1.
    var purpose1Announced = false
    var specialFeature2Announced = false
    var featuresDimmed = false
    /// Révision 4 (R4.4) — la phrase d'état de la boîte des fonctionnalités : D quand tout est refusé, F
    /// sinon, une chaîne vide sans fonctionnalité listée.
    var featuresStateKey = ""

    /// Miroir de `SupportActivities.display(rows, hasFeatures, selection)`.
    static func display(hasPurpose1Row: Bool, hasSpecialFeature2Row: Bool, hasFeatures: Bool,
                        selection: SupportSelectionMirror) -> SupportActivitiesState {
        let hasRows = hasPurpose1Row || hasSpecialFeature2Row
        let consented = (hasPurpose1Row && selection.purpose1Consented)
            || (hasSpecialFeature2Row && selection.specialFeature2OptedIn)
        let headingKey: String
        if !hasRows {
            headingKey = ""
        } else if consented {
            headingKey = SupportActivitiesKey.consented
        } else {
            headingKey = SupportActivitiesKey.ifConsent
        }
        let purpose1Inactive = hasPurpose1Row && !selection.purpose1Consented
        let specialFeature2Inactive = hasSpecialFeature2Row && !selection.specialFeature2OptedIn
        let featuresRefused = hasFeatures && selection.everythingRefused
        let featuresStateKey: String
        if !hasFeatures {
            featuresStateKey = ""
        } else if featuresRefused {
            featuresStateKey = SupportActivitiesKey.featuresAllRefused
        } else {
            featuresStateKey = SupportActivitiesKey.featuresActive
        }
        return SupportActivitiesState(
            headingKey: headingKey,
            showsWithdraw: hasRows && consented,
            blockInactive: hasRows && !consented,
            purpose1Dimmed: purpose1Inactive,
            specialFeature2Dimmed: specialFeature2Inactive,
            purpose1InactiveNote: consented && purpose1Inactive,
            specialFeature2InactiveNote: consented && specialFeature2Inactive,
            purpose1Announced: hasPurpose1Row && (!consented || selection.purpose1Consented),
            specialFeature2Announced: hasSpecialFeature2Row && (!consented || selection.specialFeature2OptedIn),
            featuresDimmed: featuresRefused,
            featuresStateKey: featuresStateKey
        )
    }

    /// Miroir de `SupportActivities.specialFeaturesSecurity` : C, ou une chaîne vide. Depuis la
    /// révision 4 (R4.3), une introduction que la liste `specialFeatureNames` suit.
    ///
    /// Seulement si la finalité spéciale 1 est servie ET qu'au moins une fonctionnalité spéciale
    /// l'est, avec un nom ; rien si le nom de la finalité spéciale 1 est vide, ni si le texte n'est pas
    /// servi. Une seule occurrence de la balise est remplacée, comme le fait `buildText` du web, et en
    /// unités UTF-16, comme `replaceFirst` du Kotlin (`replacingFirst`).
    static func specialFeaturesSecurity(template: String, specialPurposes: [SnapPurpose],
                                        specialFeatures: [SnapPurpose]) -> String {
        if specialFeatureNames(specialFeatures).isEmpty { return "" }
        let name = specialPurposes.first(where: { $0.id == 1 })?.name ?? ""
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || template.isEmpty { return "" }
        return replacingFirst(SupportActivitiesKey.purposeTag, in: template, with: name)
    }

    /// Miroir de `SupportActivities.specialFeatureNames` (révision 4, R4.3) : la liste qui suit C, les
    /// noms des fonctionnalités spéciales servies dans l'ordre des ids, sans préfixe ; un nom vide est omis.
    static func specialFeatureNames(_ specialFeatures: [SnapPurpose]) -> [String] {
        specialFeatures.sorted { $0.id < $1.id }.map { $0.name }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Miroir de `SupportActivities.featuresRejectAllHint` (révision 5, R5.2) : G, ou une chaîne vide.
    /// Seulement quand la boîte des fonctionnalités dit F (`featuresStateKey`), jamais sous D ni sans
    /// fonctionnalité ; rien sans libellé du bouton de refus, ni sans texte servi. Une seule occurrence de
    /// la balise est remplacée, comme pour C (`replacingFirst`).
    static func featuresRejectAllHint(template: String, rejectLabel: String, featuresStateKey: String) -> String {
        if featuresStateKey != SupportActivitiesKey.featuresActive
            || rejectLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "" }
        return replacingFirst(SupportActivitiesKey.buttonTag, in: template, with: rejectLabel)
    }

    /// Remplace la PREMIÈRE occurrence de `tag` par `value`, en unités UTF-16 comme `replaceFirst` du
    /// Kotlin, et rend `template` tel quel sans balise. Mesuré par le harnais de parité de la révision 5,
    /// sous Linux : collée à la balise, une marque combinante la cachait à `String.range(of:)`, et
    /// l'option `.literal`, comme `NSString`, en laissait le dernier caractère. La bibliothèque standard
    /// seule se comporte de même sous iOS et là où elle a été mesurée.
    private static func replacingFirst(_ tag: String, in template: String, with value: String) -> String {
        var units = Array(template.utf16)
        let needle = Array(tag.utf16)
        guard !needle.isEmpty, units.count >= needle.count else { return template }
        for start in 0...(units.count - needle.count) where units[start..<(start + needle.count)].elementsEqual(needle) {
            units.replaceSubrange(start..<(start + needle.count), with: value.utf16)
            return String(decoding: units, as: UTF16.self)
        }
        return template
    }

    /// Miroir de `SupportActivities.otherProcessingLink` (révision 2) : E1, ou une chaîne vide quand
    /// l'écran secondaire n'aurait rien à montrer (ni finalité spéciale, ni fonctionnalité, ni C). Depuis la
    /// révision 6 (R6.3), aussi quand le titre E2 n'est pas servi, comme `hasOtherProcessing` du web.
    static func otherProcessingLink(label: String, title: String, hasSpecialPurposes: Bool, hasFeatures: Bool,
                                    specialFeaturesSecurityText: String) -> String {
        let hasContent = hasSpecialPurposes || hasFeatures || !specialFeaturesSecurityText.isEmpty
        return hasContent && !title.isEmpty ? label : ""
    }

    /// Miroir de `SupportActivities.otherProcessingIntro` (révision 6, R6.3) : E3, ou une chaîne vide.
    /// Jamais sans le lien (`link`, ce que rend `otherProcessingLink`) ; une E3 servie vide retire la phrase,
    /// jamais le lien.
    static func otherProcessingIntro(intro: String, link: String) -> String {
        link.isEmpty ? "" : intro
    }

    /// Miroir de `SupportActivities.announcesChange` (révision 4, R4.1) : vrai chaque fois que le TEXTE
    /// de l'annonce change, et plus seulement l'intitulé ; jamais au premier affichage (`previous` nil),
    /// ni quand l'annonce est vide d'un côté ou de l'autre.
    static func announcesChange(from previous: String?, to announcement: String) -> Bool {
        guard let previous, !previous.isEmpty else { return false }
        return !announcement.isEmpty && previous != announcement
    }

    /// Miroir de `SupportActivities.announcement` (révision 2) : l'intitulé affiché, une espace, les
    /// noms des lignes séparés par « , », et un point final ; vide sans intitulé ou sans ligne. Depuis la
    /// révision 4, l'appelant ne nomme que les lignes retenues (`purpose1Announced`, `specialFeature2Announced`).
    static func announcement(heading: String, rowNames: [String]) -> String {
        if heading.isEmpty || rowNames.isEmpty { return "" }
        return heading + " " + rowNames.joined(separator: ", ") + "."
    }

    // Les marges et la bordure des boîtes (`SupportActivities.BOX_*`), celles du cadre de la révision 2 ;
    // la bordure de 1 est celle que la révision 3 demande au contour. FRONT-1540 : la marge verticale passe
    // de 4 à 8, comme en Kotlin.
    static let boxHorizontalMargin: CGFloat = 8
    static let boxVerticalMargin: CGFloat = 8
    static let boxBorderWidth: CGFloat = 1

    /// Miroir de `SupportActivities.supportBox` (révision 3, R3.2) : la boîte du bloc « accès au
    /// terminal », la MÊME sous A0 et sous A1, marges et bordure comprises. Seul ce qu'elle peint suit
    /// l'état : le cadre grisé quand le bloc est inactif, le contour neutre sinon.
    static func supportBox(blockInactive: Bool) -> ActivityBoxMirror {
        activityBox(inactive: blockInactive)
    }

    /// Miroir de `SupportActivities.featuresBox` (révision 4, R4.4) : la boîte des méthodes de traitement
    /// de l'écran secondaire, le système du bloc « accès au terminal ». La même géométrie dans les deux
    /// états ; le cadre grisé quand tout est refusé, le contour neutre sinon. Une couleur que le thème ne
    /// permet pas de calculer ne se peint pas, et la boîte garde sa place.
    static func featuresBox(featuresDimmed: Bool) -> ActivityBoxMirror {
        activityBox(inactive: featuresDimmed)
    }

    /// Miroir de `SupportActivities.activityBox`.
    private static func activityBox(inactive: Bool) -> ActivityBoxMirror {
        ActivityBoxMirror(
            horizontalMargin: boxHorizontalMargin,
            verticalMargin: boxVerticalMargin,
            borderWidth: boxBorderWidth,
            paintsFrame: inactive,
            paintsOutline: !inactive
        )
    }
}

extension ConsentStateComputer {
    /// Miroir de `SupportActivities.selection(consentData, vendorList, sirdataList, publisher)`.
    ///
    /// « Tout est refusé » croise chaque ensemble sélectionné avec la liste servie de SA base —
    /// les listes que « Tout refuser » vide (`ConsentSelector.selectAll(false)`) : `purposeConsentIds`
    /// et `purposeLIIds` sont `vendorList.purposesConsent` / `.purposesLI`, `tcfListSpecialFeatureIds`
    /// est `vendorList.specialFeatures`, et les finalités de l'éditeur portent leur base (`isLI`).
    /// Les ensembles par partenaire n'entrent pas en compte.
    var supportSelection: SupportSelectionMirror {
        SupportSelectionMirror(
            purpose1Consented: sel.purposeIds.contains(1),
            specialFeature2OptedIn: sel.specialFeatureIds.contains(2),
            everythingRefused: nothingGrantedOnTcf && nothingGrantedOnSirdata && nothingGrantedOnPublisher
        )
    }

    private var nothingGrantedOnTcf: Bool {
        sel.purposeIds.isDisjoint(with: purposeConsentIds)
            && sel.purposeLIIds.isDisjoint(with: purposeLIIds)
            && sel.specialFeatureIds.isDisjoint(with: snap.tcfListSpecialFeatureIds)
    }

    private var nothingGrantedOnSirdata: Bool {
        sel.sirdataPurposeIds.isDisjoint(with: sirdataPurposeConsentIds)
            && sel.sirdataPurposeLIIds.isDisjoint(with: sirdataPurposeLIIds)
    }

    private var nothingGrantedOnPublisher: Bool {
        let standardGranted = snap.standardPurposes.contains { sp in
            (sp.isLI ? sel.standardPurposeLIIds : sel.standardPurposeIds).contains(Int(sp.id))
        }
        let customGranted = snap.customPurposes.contains { cp in
            (cp.isLI ? sel.customPurposeLIIds : sel.customPurposeIds).contains(Int(cp.id))
        }
        return !standardGranted && !customGranted
    }
}
