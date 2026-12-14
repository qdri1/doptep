//
//  GameRule.swift
//  doptep
//
//  Created by Kudaibergen Alimtayev on 30.12.2025.
//


protocol GameRule {
    var localizationKey: String { get }
}

enum GameRuleFactory {

    static func getRule(
        teamQuantity: TeamQuantity,
        rule: String
    ) -> GameRule {
        switch teamQuantity {
        case .team2:
            return GameRuleTeam2.from(rule)
        case .team3:
            return GameRuleTeam3.from(rule)
        case .team4:
            return GameRuleTeam4.from(rule)
        case .team5, .team6, .team7, .team8, .team9, .team10, .team11, .team12:
            return GameRuleTeamManual.from(rule)
        }
    }
}

enum GameRuleTeam2: String, GameRule, CaseIterable {
    case afterTimeChangeSide
    case afterTimeStaySide

    var localizationKey: String {
        switch self {
        case .afterTimeChangeSide: return "game_rule_2_change_side"
        case .afterTimeStaySide: return "game_rule_2_stay_side"
        }
    }

    static func from(_ value: String, defaultValue: GameRuleTeam2 = .afterTimeChangeSide) -> GameRuleTeam2 {
        GameRuleTeam2(rawValue: value) ?? defaultValue
    }
}

enum GameRuleTeam3: String, GameRule, CaseIterable {
    case only2Games
    case winnerStay3
    case winnerStay4
    case winnerStayUnlimited

    var localizationKey: String {
        switch self {
        case .only2Games: return "game_rule_3_only_2_games"
        case .winnerStay3: return "game_rule_3_winner_stay_3"
        case .winnerStay4: return "game_rule_3_winner_stay_4"
        case .winnerStayUnlimited: return "game_rule_3_winner_stay_unlimited"
        }
    }

    static func from(_ value: String, defaultValue: GameRuleTeam3 = .only2Games) -> GameRuleTeam3 {
        GameRuleTeam3(rawValue: value) ?? defaultValue
    }
}

enum GameRuleTeam4: String, GameRule, CaseIterable {
    case only2Games
    case roundRobin
    case winnerStay3
    case winnerStay4
    case winnerStay5
    case winnerStay6
    case winnerStayUnlimited

    var localizationKey: String {
        switch self {
        case .only2Games: return "game_rule_4_only_2_games"
        case .roundRobin: return "game_rule_4_round_robin"
        case .winnerStay3: return "game_rule_4_winner_stay_3"
        case .winnerStay4: return "game_rule_4_winner_stay_4"
        case .winnerStay5: return "game_rule_4_winner_stay_5"
        case .winnerStay6: return "game_rule_4_winner_stay_6"
        case .winnerStayUnlimited: return "game_rule_4_winner_stay_unlimited"
        }
    }

    static func from(_ value: String, defaultValue: GameRuleTeam4 = .only2Games) -> GameRuleTeam4 {
        GameRuleTeam4(rawValue: value) ?? defaultValue
    }
}

/// Single rule for 5+ teams (tournament format): teams on the pitch are changed manually.
enum GameRuleTeamManual: String, GameRule, CaseIterable {
    case manual

    var localizationKey: String {
        switch self {
        case .manual: return "game_rule_manual"
        }
    }

    static func from(_ value: String, defaultValue: GameRuleTeamManual = .manual) -> GameRuleTeamManual {
        GameRuleTeamManual(rawValue: value) ?? defaultValue
    }
}
