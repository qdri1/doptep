//
//  GameResultsAction.swift
//  doptep
//

import Foundation

enum GameResultsAction {
    case onBackClicked
    case onPlayerResultClicked(playerResultUiModel: PlayerResultUiModel)
    case onSavePlayerResultClicked(playerResultUiModel: PlayerResultUiModel, playerResultValue: Int)
    case onTeamResultClicked(teamResultUiModel: TeamResultUiModel)
    case onSaveTeamResultClicked(teamResultUiModel: TeamResultUiModel, teamResultValue: Int)
    case onChampionsAllGamesClicked
    case onBestPlayersAllGamesClicked
    case onClearAllGamesResultsClicked
    case onClearAllGamesResultsConfirmationClicked
    case onRemovePlayerClicked(playerId: UUID)
    case onActivateClicked
    /// A locked block was tapped; `source` goes to paywall_viewed.
    case onLockedBlockClicked(source: String)
    /// The activation screen (after a purchase) was closed: refresh the billing state.
    case onActivationClosed
}
