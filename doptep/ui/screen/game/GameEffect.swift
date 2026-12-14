//
//  GameEffect.swift
//  doptep
//

import Foundation

enum GameEffect: Hashable, Identifiable, Equatable {
    case closeScreen
    case closeScreenWithResult
    case openUpdateGame(gameId: UUID)
    case openGameResultsScreen(gameId: UUID)
    case openSoundSettingsScreen
    case showOptionPlayersBottomSheet(optionPlayersUiModel: OptionPlayersUiModel)
    case showPlayerResultBottomSheet(playerResultUiModel: PlayerResultUiModel)
    case showTeamResultBottomSheet(teamResultUiModel: TeamResultUiModel)
    case showLiveGameResultBottomSheet(liveGameResultUiModel: LiveGameResultUiModel)
    case showStayTeamSelectionBottomSheet
    case showDeleteGameConfirmationBottomSheet
    case showClearResultsConfirmationBottomSheet
    case showFinishGameConfirmationBottomSheet
    case showGoBackConfirmationBottomSheet
    case showGameInfoBottomSheet
    case openLimitPaywall
    case openPaywall(source: String)
    case openActivatedScreen
    case showBestPlayersBottomSheet(bestPlayers: [BestPlayerUiModel])
    case showChampionsBottomSheet(champions: ChampionsUiModel)
    case showGameHistorySheet(history: [GameHistoryEntryUiModel])
    case showSnackbar(message: String)

    var id: String {
        switch self {
        case .closeScreen: return "closeScreen"
        case .closeScreenWithResult: return "closeScreenWithResult"
        case .openUpdateGame(let gameId): return "openUpdateGame_\(gameId)"
        case .openGameResultsScreen(let gameId): return "openGameResultsScreen_\(gameId)"
        case .openSoundSettingsScreen: return "openSoundSettingsScreen"
        case .showOptionPlayersBottomSheet: return "showOptionPlayersBottomSheet"
        case .showPlayerResultBottomSheet: return "showPlayerResultBottomSheet"
        case .showTeamResultBottomSheet: return "showTeamResultBottomSheet"
        case .showLiveGameResultBottomSheet: return "showLiveGameResultBottomSheet"
        case .showStayTeamSelectionBottomSheet: return "showStayTeamSelectionBottomSheet"
        case .showDeleteGameConfirmationBottomSheet: return "showDeleteGameConfirmationBottomSheet"
        case .showClearResultsConfirmationBottomSheet: return "showClearResultsConfirmationBottomSheet"
        case .showFinishGameConfirmationBottomSheet: return "showFinishGameConfirmationBottomSheet"
        case .showGoBackConfirmationBottomSheet: return "showGoBackConfirmationBottomSheet"
        case .showGameInfoBottomSheet: return "showGameInfoBottomSheet"
        case .openLimitPaywall: return "openLimitPaywall"
        case .openPaywall(let source): return "openPaywall_\(source)"
        case .openActivatedScreen: return "openActivatedScreen"
        case .showBestPlayersBottomSheet: return "showBestPlayersBottomSheet"
        case .showChampionsBottomSheet: return "showChampionsBottomSheet"
        case .showGameHistorySheet: return "showGameHistorySheet"
        case .showSnackbar(let message): return "showSnackbar_\(message)"
        }
    }

    static func == (lhs: GameEffect, rhs: GameEffect) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
