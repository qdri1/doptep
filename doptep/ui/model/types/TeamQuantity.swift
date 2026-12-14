//
//  TeamQuantity.swift
//  doptep
//
//  Created by Kudaibergen Alimtayev on 30.12.2025.
//


enum TeamQuantity: Int, CaseIterable {
    case team2 = 2
    case team3 = 3
    case team4 = 4
    case team5 = 5
    case team6 = 6
    case team7 = 7
    case team8 = 8
    case team9 = 9
    case team10 = 10
    case team11 = 11
    case team12 = 12

    /// More than 4 teams is a tournament format: no auto rotation, teams are changed manually.
    var isManual: Bool {
        rawValue > TeamQuantity.team4.rawValue
    }

    static func from(_ value: Int, defaultValue: TeamQuantity = .team3) -> TeamQuantity {
        TeamQuantity(rawValue: value) ?? defaultValue
    }
}
