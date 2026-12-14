//
//  GameResultsEffect.swift
//  doptep
//

import Foundation

enum GameResultsEffect: Hashable, Identifiable, Equatable {
    case closeScreen
    case showPlayerResultBottomSheet(playerResultUiModel: PlayerResultUiModel)
    case showTeamResultBottomSheet(teamResultUiModel: TeamResultUiModel)
    case showSnackbar(message: String)
    case showBestPlayersBottomSheet(bestPlayers: [BestPlayerUiModel])
    case showChampionsBottomSheet(champions: ChampionsUiModel)
    case showClearAllGamesResultsConfirmationBottomSheet
    case openPaywall(source: String)

    var id: String {
        switch self {
        case .closeScreen: return "closeScreen"
        case .showPlayerResultBottomSheet: return "showPlayerResultBottomSheet"
        case .showTeamResultBottomSheet: return "showTeamResultBottomSheet"
        case .showSnackbar(let message): return "showSnackbar_\(message)"
        case .showBestPlayersBottomSheet: return "showBestPlayersBottomSheet"
        case .showChampionsBottomSheet: return "showChampionsBottomSheet"
        case .showClearAllGamesResultsConfirmationBottomSheet: return "showClearAllGamesResultsConfirmationBottomSheet"
        case .openPaywall(let source): return "openPaywall_\(source)"
        }
    }

    static func == (lhs: GameResultsEffect, rhs: GameResultsEffect) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
