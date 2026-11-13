//
//  CarteDeDemo.swift
//  metroreader
//

import Foundation


/// La carte de test de la présentation.
///
/// Une carte inventée, écrite comme la carte l'écrirait : un Navigo Annuel et
/// quatre jours de trajets parisiens, en métro et en 67. Les codes d'arrêt sont
/// ceux du référentiel, les dates partent de l'instant où on la fabrique —
/// l'avant-dernière validation tombe une demi-heure avant, et les minuteurs ont
/// quelque chose à compter. Elle sert à qui n'a pas sa carte sous la main, et à
/// montrer l'historique et les voyages qu'une carte neuve n'a pas encore.
enum CarteDeDemo {
    /// Un numéro qu'aucune carte réelle ne porte : la fiche se reconnaît par lui.
    static let cardID: UInt64 = 1_000_000_001
    static let nom = "Bienvenue sur NaviReader"
    static let image = "Pride"

    /// Une validation : il y a combien de minutes, sur quel mode, où.
    private struct Validation {
        let ilYA: Int          // minutes avant maintenant
        let mode: Int          // 1 bus urbain, 3 métro
        let transition: Int    // 1 entrée, 4 contrôle
        let course: Int
        let arret: Int
        let valideur: Int
        var resultat: Int? = nil
    }

    private static let jour = 24 * 60

    /// Hier soir à 18 h 42, à partir de maintenant : les trajets des jours
    /// passés gardent leurs heures de bureau quelle que soit l'heure d'ouverture.
    private static func ilYA(jours: Int, a heure: Int, _ minute: Int, maintenant: Date) -> Int {
        let minutesDuJour = intercodeCalendar.component(.hour, from: maintenant) * 60
                          + intercodeCalendar.component(.minute, from: maintenant)
        return jours * jour + minutesDuJour - (heure * 60 + minute)
    }

    /// Les validations, la plus récente en tête, comme la carte les range.
    private static func validations(_ maintenant: Date) -> [Validation] {
        func t(_ j: Int, _ h: Int, _ m: Int) -> Int { ilYA(jours: j, a: h, m, maintenant: maintenant) }
        return [
            // Aujourd'hui : le 67 de Jussieu à Place d'Italie, puis la 6.
            Validation(ilYA: 32, mode: 3, transition: 1, course: 6, arret: 7392, valideur: 41_210),
            Validation(ilYA: 51, mode: 1, transition: 1, course: 67, arret: 1497, valideur: 8_675),
            // Hier : Bastille le matin, Châtelet le soir.
            Validation(ilYA: t(1, 18, 42), mode: 3, transition: 1, course: 1, arret: 640, valideur: 40_118),
            Validation(ilYA: t(1, 8, 51), mode: 3, transition: 1, course: 1, arret: 6320, valideur: 40_772),
            // Avant-hier : République, Odéon, et le 67 pour rentrer.
            Validation(ilYA: t(2, 19, 5), mode: 1, transition: 1, course: 67, arret: 1538, valideur: 8_402),
            Validation(ilYA: t(2, 13, 20), mode: 3, transition: 1, course: 4, arret: 576, valideur: 40_356),
            Validation(ilYA: t(2, 9, 2), mode: 3, transition: 1, course: 5, arret: 4208, valideur: 41_003),
            // Il y a trois jours : Gare de Lyon, puis Pigalle.
            Validation(ilYA: t(3, 18, 15), mode: 3, transition: 1, course: 2, arret: 15968, valideur: 40_590),
            Validation(ilYA: t(3, 8, 47), mode: 3, transition: 1, course: 1, arret: 4736, valideur: 40_901),
        ]
    }

    /// Ce que la carte garde à part : une double validation sur la 1 à
    /// Châtelet, une minute avant celle qui est passée.
    private static func speciales(_ maintenant: Date) -> [Validation] {
        [
            Validation(ilYA: ilYA(jours: 1, a: 18, 41, maintenant: maintenant), mode: 3, transition: 1,
                       course: 1, arret: 640, valideur: 40_118, resultat: 0x30),
        ]
    }

    // MARK: L'écriture

    private static func bits(_ valeur: Int, _ largeur: Int) -> String {
        let b = String(valeur, radix: 2)
        return String(repeating: "0", count: max(0, largeur - b.count)) + b
    }

    /// Le jour Intercode : le nombre de jours depuis le 1er janvier 1997.
    private static func jourIntercode(_ date: Date) -> Int {
        let epoque = intercodeCalendar.date(from: DateComponents(year: 1997, month: 1, day: 1))!
        return intercodeCalendar.dateComponents([.day], from: epoque,
                                                to: intercodeCalendar.startOfDay(for: date)).day ?? 0
    }

    private static func contrat(_ maintenant: Date) -> [String: Any] {
        let debut = intercodeCalendar.date(byAdding: .month, value: -2, to: maintenant)!
        let fin = intercodeCalendar.date(byAdding: .month, value: 10, to: maintenant)!
        let vente = intercodeCalendar.date(byAdding: .day, value: -5, to: debut)!
        return [
            "ContractSlot": "1",
            "ContractBitmap": [
                "ContractStatus": "00000001",
                "ContractSerialNumber": bits(101_202_303, 32),
                "ContractAuthenticator": "0000000001011010",
                "ContractTariff": bits(0x0002, 16),
                "ContractProvider": "00000000",
                "ContractSaleData": [
                    "ContractValiditySaleDevice": "0111000100001001",
                    "ContractValiditySaleDate": bits(jourIntercode(vente), 14),
                    "ContractValiditySaleAgent": "00000011",
                ],
                "ContractValidityInfoBitmap": [
                    "ContractValidityZones": "00011111",
                    "ContractValidityStartDate": bits(jourIntercode(debut), 14),
                    "ContractValidityEndDate": bits(jourIntercode(fin), 14),
                ],
            ] as [String: Any],
            "BetterContract": [
                "ContractListBitmap": [
                    "ContractListTariffGroup": [
                        "ContractListTariffPriority": "0001",
                        "ContractListTariffKey": "0000",
                        "ContractListTariffStructure": "11111111",
                    ],
                    "ContractListPointer": "00001",
                ] as [String: Any],
            ],
        ]
    }

    private static func evenement(_ v: Validation, _ maintenant: Date, contrats: [[String: Any]]) -> [String: Any] {
        let instant = maintenant.addingTimeInterval(TimeInterval(-v.ilYA * 60))
        let minutes = intercodeCalendar.component(.hour, from: instant) * 60
                    + intercodeCalendar.component(.minute, from: instant)
        var details: [String: Any] = [
            "EventDevice": bits(v.valideur, 16),
            "EventLocationId": bits(v.arret, 16),
            "EventRouteNumber": bits(v.course, 16),
            "EventServiceProvider": bits(3, 8),
            "EventContractPointer": "00001",
            "EventCode": bits(v.mode << 4 | v.transition, 8),
        ]
        if let resultat = v.resultat { details["EventResult"] = bits(resultat, 8) }
        let e: [String: Any] = [
            "EventDateStamp": bits(jourIntercode(instant), 14),
            "EventTimeStamp": bits(minutes, 11),
            "EventBitmap": details,
        ]
        return figerContratPaye(e, parmi: contrats)
    }

    /// La carte entière, au format d'un fichier .metropass.
    static func fichier(maintenant: Date = Date()) -> [String: Any] {
        let contrats = [contrat(maintenant)]
        let finAppli = intercodeCalendar.date(byAdding: .year, value: 8, to: maintenant)!
        return [
            "cardID": cardID,
            "icc": "",
            "nickname": nom,
            "imageName": image,
            "envHolder": [
                "EnvApplicationVersionNumber": "001001",
                "EnvBitmap": [
                    "EnvNetworkId": "001001010000100100000001",
                    "EnvApplicationIssuerId": "00000000",
                    "EnvApplicationValidityEndDate": bits(jourIntercode(finAppli), 14),
                    "EnvAuthenticator": "0101101001011010",
                ],
                "HolderBitmap": [
                    "HolderDataBitmap": [
                        "HolderDataCardStatus": "0010",
                        "HolderDataCommercialID": "000101",
                    ],
                ],
            ] as [String: Any],
            "contracts": contrats,
            "events": validations(maintenant).map { evenement($0, maintenant, contrats: contrats) },
            "specialEvents": speciales(maintenant).map { evenement($0, maintenant, contrats: contrats) },
        ]
    }

    static var donnees: Data? {
        try? JSONSerialization.data(withJSONObject: fichier())
    }
}
