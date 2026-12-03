import Foundation

// MARK: - FRONT-1525, révision 3 : les deux groupes de l'écran des activités, recopiés en Swift
//
// La règle vit en Kotlin partagé (`PurposeGroups`, `shared/src/commonMain/kotlin/com/sirdata/cmp/
// localize/PurposeGroups.kt`) : c'est elle qu'Android appelle, et elle que `commonTest` épingle. Elle
// est RECOPIÉE ici pour la raison de `SupportActivitiesMirror.swift` : le Swift du paquet ne nomme
// jamais un symbole Kotlin ajouté dans la même PR (règle FRONT-1274, gardée par
// `scripts/check-ios-abi.sh --consumers`).
//
// Une différence, que le binaire impose : le Kotlin lit la marque que l'API sert sur les finalités de
// la liste Sirdata (le champ `otherChannels` de `SirdataListPurpose`), et le binaire committé ne
// l'exporte pas encore. Le Swift recopie donc la liste que l'API écrit en dur
// (`otherChannelsSirdataPurposes`). Conséquence tant qu'il en est ainsi : une liste servie sans la
// marque (un cache d'avant le déploiement de l'API) range quand même ces finalités dans le groupe 2.
//
// À faire converger dès qu'une PR part d'un binaire qui porte `PurposeGroups` : remplacer ce fichier
// par des appels, lire le champ servi au lieu de la constante, et les clés par `LocaleKey`.

/// Les trois clés de la révision 3, écrites en littéral à CET endroit seulement : `LocaleKey` ne les
/// porte pas dans le binaire committé. Valeurs identiques à `LocaleKey.PURPOSES_GROUP_*` ; repasser par
/// `LocaleKey` dès le binaire régénéré.
enum PurposeGroupKey {
    /// Le titre du groupe 1, qui tient l'en-tête de la liste.
    static let sitesAndApps = "purposes.groupSitesAndApps"
    /// Le titre du groupe 2.
    static let otherChannels = "purposes.groupOtherChannels"
    /// La phrase sous le titre du groupe 2.
    static let otherChannelsNote = "purposes.groupOtherChannelsNote"
}

/// Miroir de `StackContent` (révision 3) : ce qu'une pile AFFICHE, ses finalités TCF, ses
/// fonctionnalités spéciales et ses finalités Sirdata que l'écran liste. Ce sont ses lignes imbriquées
/// (`ConsentViewModel`), et ce que le rangement en deux groupes lit.
struct StackContentMirror: Equatable {
    var tcfPurposeIds: [Int] = []
    var specialFeatureIds: [Int] = []
    var sirdataPurposeIds: [Int] = []

    /// Miroir de `StackContent.isShown` : une pile qui n'affiche rien ne compte dans aucun groupe.
    var isShown: Bool { !tcfPurposeIds.isEmpty || !specialFeatureIds.isEmpty || !sirdataPurposeIds.isEmpty }
}

enum PurposeGroupsMirror {
    /// La finalité TCF 1, que le bloc « accès au terminal » porte : aucune pile ne l'affiche.
    static let purpose1Id = 1

    /// Les finalités Sirdata « autres canaux », telles que l'API les écrit en dur (cahier des charges
    /// R3.3, `sirdataPurposesOnOtherChannels` côté API). À remplacer par le champ servi
    /// `otherChannels` dès le binaire régénéré.
    static let otherChannelsSirdataPurposes: Set<Int> = [1, 2, 3, 4, 7, 13, 14]

    /// Miroir de `PurposeGroups.otherChannelsPurposeIds(purposes)` : les finalités de la liste servie
    /// qui sont marquées « autres canaux » — ici, celles de la liste en dur que la liste servie porte.
    static func otherChannelsPurposeIds(sirdataPurposeIds: [Int]) -> Set<Int> {
        otherChannelsSirdataPurposes.intersection(sirdataPurposeIds)
    }

    /// Miroir de `PurposeGroups.isOtherChannelsPurpose` : une finalité Sirdata affichée seule va dans le
    /// groupe 2 quand elle est marquée.
    static func isOtherChannelsPurpose(_ sirdataPurposeId: Int, otherChannelsPurposeIds: Set<Int>) -> Bool {
        otherChannelsPurposeIds.contains(sirdataPurposeId)
    }

    /// Miroir de `PurposeGroups.stackContent` : ce qu'une pile affiche, avec les filtres de sa ligne — ses
    /// finalités TCF listées en consentement ou en intérêt légitime, hors la finalité 1 ; ses
    /// fonctionnalités spéciales listées ; ses finalités Sirdata listées en consentement ou en intérêt
    /// légitime.
    static func stackContent(tcfPurposeIds: [Int], specialFeatureIds: [Int], sirdataPurposeIds: [Int],
                             listedTcfPurposeIds: Set<Int>, listedSpecialFeatureIds: Set<Int>,
                             listedSirdataPurposeIds: Set<Int>) -> StackContentMirror {
        StackContentMirror(
            tcfPurposeIds: tcfPurposeIds.filter { $0 != purpose1Id && listedTcfPurposeIds.contains($0) },
            specialFeatureIds: specialFeatureIds.filter { listedSpecialFeatureIds.contains($0) },
            sirdataPurposeIds: sirdataPurposeIds.filter { listedSirdataPurposeIds.contains($0) }
        )
    }

    /// Miroir de `PurposeGroups.isOtherChannelsStack` : une pile Sirdata va dans le groupe 2 quand elle
    /// n'affiche ni finalité TCF ni fonctionnalité spéciale, et que toutes les finalités Sirdata qu'elle
    /// affiche, au moins une, sont marquées.
    static func isOtherChannelsStack(_ content: StackContentMirror, otherChannelsPurposeIds: Set<Int>) -> Bool {
        content.tcfPurposeIds.isEmpty
            && content.specialFeatureIds.isEmpty
            && !content.sirdataPurposeIds.isEmpty
            && content.sirdataPurposeIds.allSatisfy { otherChannelsPurposeIds.contains($0) }
    }

    /// Miroir de `PurposeGroups.showsTitles` : les titres s'affichent seulement si chaque groupe a au
    /// moins une ligne affichée, qu'aucune finalité personnalisée de l'éditeur ne l'est, et que les trois
    /// textes ne sont pas vides. Sinon la liste est celle d'avant, sous l'en-tête « Les finalités ».
    static func showsTitles(sitesAndAppsRows: Int, otherChannelsRows: Int, showsCustomPurposes: Bool,
                            sitesAndAppsTitle: String, otherChannelsTitle: String, otherChannelsNote: String) -> Bool {
        sitesAndAppsRows > 0
            && otherChannelsRows > 0
            && !showsCustomPurposes
            && !sitesAndAppsTitle.isEmpty
            && !otherChannelsTitle.isEmpty
            && !otherChannelsNote.isEmpty
    }
}
