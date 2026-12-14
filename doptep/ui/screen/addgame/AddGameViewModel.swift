//
//  AddGameViewModel.swift
//  doptep
//

import Foundation
import SwiftUI

private let defaultTimeInMinutes = 7
private let defaultTabIndex = 0

enum ScreenStateType {
    case add
    case update
}

@MainActor
final class AddGameViewModel: ObservableObject {

    private let gameId: UUID?
    private let gameRepository: GameRepository
    private let liveGameRepository: LiveGameRepository
    private let teamRepository: TeamRepository
    private let teamHistoryRepository: TeamHistoryRepository
    private let playerRepository: PlayerRepository
    private let playerHistoryRepository: PlayerHistoryRepository

    @Published var screenStateType: ScreenStateType = .add
    @Published var gameNameFieldState: String = ""
    @Published var timeInMinuteFieldState: String = ""
    @Published var pitchSurfaceState: PitchSurface = .grass
    @Published var gameFormatState: GameFormat = .format5x5
    @Published var teamQuantityState: TeamQuantity = .team3
    @Published var gameRuleState: GameRule = GameRuleTeam3.only2Games
    @Published var selectedTeamTabIndex: Int = defaultTabIndex

    @Published var teamColors: [TeamColor] = []
    @Published var teamNameFields: [String] = []
    @Published var playersTextFields: [[String]] = []
    @Published var playersNumberFields: [[String]] = []

    @Published var effect: AddGameEffect? = nil
    @Published var snackbarMessage: String? = nil

    // The view model may be recreated by navigationDestination, so open/close are tracked
    // from the screen's onAppear/onDisappear and guarded by these flags.
    private var usedDefaults = false
    private var didTrackOpened = false
    private var didTrackClosed = false
    private var didCreateGame = false

    private var gameUiModel: GameUiModel? = nil
    private var teamUiModelList: [TeamUiModel] = []
    private var playerUiModelList: [[PlayerUiModel]] = []

    init(
        gameId: UUID? = nil,
        gameRepository: GameRepository,
        liveGameRepository: LiveGameRepository,
        teamRepository: TeamRepository,
        teamHistoryRepository: TeamHistoryRepository,
        playerRepository: PlayerRepository,
        playerHistoryRepository: PlayerHistoryRepository
    ) {
        self.gameId = gameId
        self.gameRepository = gameRepository
        self.liveGameRepository = liveGameRepository
        self.teamRepository = teamRepository
        self.teamHistoryRepository = teamHistoryRepository
        self.playerRepository = playerRepository
        self.playerHistoryRepository = playerHistoryRepository

        screenStateType = gameId == nil ? .add : .update
        initializeTeamData()
        fetchGame()
    }

    func onScreenAppeared() {
        guard screenStateType == .add, !didTrackOpened else { return }
        didTrackOpened = true
        Analytics.shared.track(AnalyticsEvent.addGameOpened)
    }

    /// Covers the back button and the swipe-back gesture alike.
    func onScreenDisappeared() {
        guard screenStateType == .add, didTrackOpened, !didCreateGame, !didTrackClosed else { return }
        didTrackClosed = true
        Analytics.shared.track(AnalyticsEvent.addGameClosed)
    }

    private func initializeTeamData() {
        let quantity = teamQuantityState.rawValue
        teamColors = (0..<quantity).map { TeamColor.allCases[$0 % TeamColor.allCases.count] }
        teamNameFields = Array(repeating: "", count: quantity)
        playersTextFields = (0..<quantity).map { _ in
            Array(repeating: "", count: gameFormatState.playerQuantity)
        }
        playersNumberFields = (0..<quantity).map { _ in
            Array(repeating: "", count: gameFormatState.playerQuantity)
        }
    }

    func send(_ action: AddGameAction) {
        switch action {
        case .closeScreen:
            effect = .closeScreen
        case .onGameTextValueChanged(let value):
            gameNameFieldState = value
        case .onTimeTextValueChanged(let value):
            timeInMinuteFieldState = value
        case .onPitchSurfaceSelected(let pitchSurface):
            pitchSurfaceState = pitchSurface
        case .onGameFormatSelected(let format):
            onGameFormatSelected(format)
        case .onTeamQuantitySelected(let teamQuantity):
            onTeamQuantitySelected(teamQuantity)
        case .onGameRuleSelected(let rule):
            gameRuleState = rule
        case .onTeamTabClicked(let tabIndex):
            selectedTeamTabIndex = tabIndex
        case .onTeamColorClicked:
            effect = .showColorsBottomSheet
        case .onTeamColorSelected(let color):
            onTeamColorSelected(color)
        case .onTeamNameValueChanged(let tabIndex, let value):
            onTeamNameValueChanged(tabIndex: tabIndex, value: value)
        case .onPlayerNameValueChanged(let tabIndex, let fieldIndex, let value):
            onPlayerNameValueChanged(tabIndex: tabIndex, fieldIndex: fieldIndex, value: value)
        case .onPlayerNumberValueChanged(let tabIndex, let fieldIndex, let value):
            onPlayerNumberValueChanged(tabIndex: tabIndex, fieldIndex: fieldIndex, value: value)
        case .onAddPlayerClicked(let tabIndex):
            addPlayerFieldToTab(tabIndex: tabIndex)
        case .onFinishClicked:
            onFinishClicked()
        }
    }

    private func fetchGame() {
        guard let gameId = gameId else { return }

        Task {
            do {
                if let gameUiModel = try gameRepository.getGame(id: gameId) {
                    self.gameUiModel = gameUiModel
                    self.gameNameFieldState = gameUiModel.name
                    self.timeInMinuteFieldState = "\(gameUiModel.timeInMinutes)"
                    self.gameFormatState = gameUiModel.gameFormat
                    self.pitchSurfaceState = gameUiModel.pitchSurface
                    self.teamQuantityState = gameUiModel.teamQuantity
                    self.gameRuleState = gameUiModel.gameRule

                    let teams = try teamRepository.getTeams(gameId: gameUiModel.id)
                    self.teamUiModelList = teams
                    self.teamColors = teams.map { $0.color }
                    self.teamNameFields = teams.map { $0.name }

                    var allPlayers: [[PlayerUiModel]] = []
                    var allPlayerNames: [[String]] = []
                    var allPlayerNumbers: [[String]] = []
                    for team in teams {
                        let players = try playerRepository.getPlayers(teamId: team.id).sorted { $0.name < $1.name }
                        allPlayers.append(players)
                        allPlayerNames.append(players.map { $0.name })
                        allPlayerNumbers.append(players.map { $0.number.map { "\($0)" } ?? "" })
                    }
                    self.playerUiModelList = allPlayers
                    self.playersTextFields = allPlayerNames
                    self.playersNumberFields = allPlayerNumbers
                }
            } catch {
                snackbarMessage = "Error loading game"
            }
        }
    }

    private func onGameFormatSelected(_ format: GameFormat) {
        gameFormatState = format

        if screenStateType == .add {
            let quantity = teamQuantityState.rawValue
            playersTextFields = (0..<quantity).map { _ in
                Array(repeating: "", count: format.playerQuantity)
            }
            playersNumberFields = (0..<quantity).map { _ in
                Array(repeating: "", count: format.playerQuantity)
            }
        }
    }

    private func onTeamQuantitySelected(_ teamQuantity: TeamQuantity) {
        if selectedTeamTabIndex >= teamQuantity.rawValue {
            selectedTeamTabIndex = defaultTabIndex
        }
        teamQuantityState = teamQuantity

        switch teamQuantity {
        case .team2:
            gameRuleState = GameRuleTeam2.afterTimeChangeSide
        case .team3:
            gameRuleState = GameRuleTeam3.only2Games
        case .team4:
            gameRuleState = GameRuleTeam4.only2Games
        case .team5, .team6, .team7, .team8, .team9, .team10, .team11, .team12:
            gameRuleState = GameRuleTeamManual.manual
        }

        let quantity = teamQuantity.rawValue
        teamColors = (0..<quantity).map { TeamColor.allCases[$0 % TeamColor.allCases.count] }
        teamNameFields = Array(repeating: "", count: quantity)
        playersTextFields = (0..<quantity).map { _ in
            Array(repeating: "", count: gameFormatState.playerQuantity)
        }
        playersNumberFields = (0..<quantity).map { _ in
            Array(repeating: "", count: gameFormatState.playerQuantity)
        }
    }

    private func onTeamColorSelected(_ color: TeamColor) {
        guard selectedTeamTabIndex < teamColors.count else { return }
        teamColors[selectedTeamTabIndex] = color
    }

    private func onTeamNameValueChanged(tabIndex: Int, value: String) {
        guard tabIndex < teamNameFields.count else { return }
        teamNameFields[tabIndex] = value
    }

    private func onPlayerNameValueChanged(tabIndex: Int, fieldIndex: Int, value: String) {
        guard tabIndex < playersTextFields.count,
              fieldIndex < playersTextFields[tabIndex].count else { return }
        playersTextFields[tabIndex][fieldIndex] = value
    }

    private func onPlayerNumberValueChanged(tabIndex: Int, fieldIndex: Int, value: String) {
        guard tabIndex < playersNumberFields.count,
              fieldIndex < playersNumberFields[tabIndex].count else { return }
        playersNumberFields[tabIndex][fieldIndex] = value
    }

    private func addPlayerFieldToTab(tabIndex: Int) {
        guard tabIndex < playersTextFields.count else { return }
        playersTextFields[tabIndex].append("")
        if tabIndex < playersNumberFields.count {
            playersNumberFields[tabIndex].append("")
        }
    }

    private func onFinishClicked() {
        if screenStateType == .add {
            applyDefaults()
        }
        guard checkRequiredFields() else { return }

        Task {
            switch screenStateType {
            case .add:
                await addGame()
            case .update:
                await updateGame()
            }
        }
    }

    private func addGame() async {
        do {
            let ruleName: String
            switch gameRuleState {
            case let rule as GameRuleTeam2:
                ruleName = rule.rawValue
            case let rule as GameRuleTeam3:
                ruleName = rule.rawValue
            case let rule as GameRuleTeam4:
                ruleName = rule.rawValue
            case let rule as GameRuleTeamManual:
                ruleName = rule.rawValue
            default:
                ruleName = ""
            }

            let gameModel = GameModel(
                name: gameNameFieldState.trimmingCharacters(in: .whitespaces),
                format: gameFormatState.rawValue,
                teamQuantity: teamQuantityState.rawValue,
                rule: ruleName,
                timeInMinutes: Int(timeInMinuteFieldState) ?? defaultTimeInMinutes,
                pitchSurface: pitchSurfaceState.rawValue
            )
            gameRepository.saveGame(gameModel)
            let newGameId = gameModel.id

            var savedTeamIds: [UUID] = []

            for (index, teamName) in teamNameFields.enumerated() {
                let teamModel = TeamModel(
                    gameId: newGameId,
                    name: teamName.trimmingCharacters(in: .whitespaces),
                    color: teamColors[safe: index]?.rawValue ?? TeamColor.red.rawValue,
                    sortIndex: index
                )
                let teamId = teamRepository.saveTeam(teamModel)
                savedTeamIds.append(teamId)

                let teamHistory = teamModel.toTeamHistoryModel()
                teamHistoryRepository.saveTeamHistory(teamHistory)

                if let players = playersTextFields[safe: index] {
                    let numbers = playersNumberFields[safe: index] ?? []
                    for (playerIndex, playerName) in players.enumerated() where !playerName.isEmpty {
                        let numberStr = numbers[safe: playerIndex] ?? ""
                        let playerModel = PlayerModel(
                            teamId: teamId,
                            name: playerName.trimmingCharacters(in: .whitespaces),
                            number: Int(numberStr)
                        )
                        let _ = playerRepository.savePlayer(playerModel)
                        let playerHistory = playerModel.toPlayerHistoryModel()
                        playerHistoryRepository.savePlayerHistory(playerHistory)
                    }
                }
            }

            let teams = try teamRepository.getTeams(gameId: newGameId)
            let leftTeam = teams[safe: 0]
            let rightTeam = teams[safe: 1]

            let liveGameModel = LiveGameModel(
                gameId: newGameId,
                leftTeamId: leftTeam?.id ?? UUID(),
                leftTeamName: leftTeam?.name ?? "",
                leftTeamColor: leftTeam?.color.rawValue ?? TeamColor.red.rawValue,
                rightTeamId: rightTeam?.id ?? UUID(),
                rightTeamName: rightTeam?.name ?? "",
                rightTeamColor: rightTeam?.color.rawValue ?? TeamColor.blue.rawValue
            )
            let _ = liveGameRepository.saveLiveGame(liveGameModel)

            try gameRepository.saveContext()

            didCreateGame = true
            Analytics.shared.track(AnalyticsEvent.gameCreated, [
                AnalyticsParam.teamQuantity: teamQuantityState.rawValue,
                AnalyticsParam.gameFormat: gameFormatState.rawValue,
                AnalyticsParam.matchMinutes: gameModel.timeInMinutes,
                AnalyticsParam.rule: analyticsValue(gameRuleState),
                AnalyticsParam.pitchSurface: analyticsValue(pitchSurfaceState),
                AnalyticsParam.usedDefaults: usedDefaults,
            ])

            effect = .openGameScreen(gameId: newGameId)
        } catch {
            snackbarMessage = "Error creating game"
        }
    }

    private func updateGame() async {
        guard let gameId = gameId, let gameUiModel = gameUiModel else { return }

        do {
            // Update game name and time
            let updatedGame = GameUiModel(
                id: gameUiModel.id,
                name: gameNameFieldState.trimmingCharacters(in: .whitespaces),
                gameFormat: gameFormatState,
                teamQuantity: gameUiModel.teamQuantity,
                gameRule: gameRuleState,
                timeInMinutes: Int(timeInMinuteFieldState) ?? defaultTimeInMinutes,
                modifiedTime: gameUiModel.modifiedTime,
                pitchSurface: pitchSurfaceState
            )
            try gameRepository.updateGame(updatedGame)

            // Update teams and players
            for (teamIndex, teamName) in teamNameFields.enumerated() {
                guard let teamUiModel = teamUiModelList[safe: teamIndex] else { continue }

                let updatedTeam = TeamUiModel(
                    id: teamUiModel.id,
                    gameId: teamUiModel.gameId,
                    name: teamName.trimmingCharacters(in: .whitespaces),
                    color: teamColors[safe: teamIndex] ?? .red,
                    games: teamUiModel.games,
                    wins: teamUiModel.wins,
                    draws: teamUiModel.draws,
                    loses: teamUiModel.loses,
                    goals: teamUiModel.goals,
                    conceded: teamUiModel.conceded,
                    points: teamUiModel.points
                )
                try teamRepository.updateTeam(updatedTeam)

                if let historyTeam = try teamHistoryRepository.getTeamHistory(teamId: teamUiModel.id) {
                    let updatedHistory = TeamUiModel(
                        id: historyTeam.id,
                        gameId: historyTeam.gameId,
                        name: teamName.trimmingCharacters(in: .whitespaces),
                        color: teamColors[safe: teamIndex] ?? .red,
                        games: historyTeam.games,
                        wins: historyTeam.wins,
                        draws: historyTeam.draws,
                        loses: historyTeam.loses,
                        goals: historyTeam.goals,
                        conceded: historyTeam.conceded,
                        points: historyTeam.points
                    )
                    try teamHistoryRepository.updateTeamHistory(updatedHistory)
                }

                // Update existing players
                let existingPlayers = playerUiModelList[safe: teamIndex] ?? []
                let newPlayerNames = playersTextFields[safe: teamIndex] ?? []
                let newPlayerNumbers = playersNumberFields[safe: teamIndex] ?? []

                for (playerIndex, playerName) in newPlayerNames.enumerated() {
                    let trimmedName = playerName.trimmingCharacters(in: .whitespaces)
                    let newNumber = Int(newPlayerNumbers[safe: playerIndex] ?? "")

                    if let existingPlayer = existingPlayers[safe: playerIndex] {
                        // Update existing player

                        if trimmedName.isEmpty {
                            try playerRepository.deletePlayer(id: existingPlayer.id)
                        } else {
                            if trimmedName != existingPlayer.name {
                                try playerRepository.deletePlayer(id: existingPlayer.id)

                                let newPlayer = PlayerModel(
                                    teamId: teamUiModel.id,
                                    name: trimmedName,
                                    goals: existingPlayer.goals,
                                    assists: existingPlayer.assists,
                                    dribbles: existingPlayer.dribbles,
                                    passes: existingPlayer.passes,
                                    shots: existingPlayer.shots,
                                    saves: existingPlayer.saves,
                                    tackles: existingPlayer.tackles,
                                    yellowCards: existingPlayer.yellowCards,
                                    redCards: existingPlayer.redCards,
                                    number: newNumber
                                )
                                let _ = playerRepository.savePlayer(newPlayer)

                                if let historyPlayer = try playerHistoryRepository.getPlayerHistory(teamId: newPlayer.teamId, playerName: newPlayer.name) {
                                    try playerHistoryRepository.deletePlayerHistory(playerId: historyPlayer.id)

                                    let newPlayerHistory = PlayerModel(
                                        id: newPlayer.id,
                                        teamId: newPlayer.teamId,
                                        name: newPlayer.name,
                                        goals: historyPlayer.goals,
                                        assists: historyPlayer.assists,
                                        dribbles: historyPlayer.dribbles,
                                        passes: historyPlayer.passes,
                                        shots: historyPlayer.shots,
                                        saves: historyPlayer.saves,
                                        tackles: historyPlayer.tackles,
                                        yellowCards: historyPlayer.yellowCards,
                                        redCards: historyPlayer.redCards,
                                        number: newNumber
                                    )
                                    playerHistoryRepository.savePlayerHistory(newPlayerHistory.toPlayerHistoryModel())
                                } else {
                                    let newPlayerHistory = PlayerModel(
                                        id: newPlayer.id,
                                        teamId: newPlayer.teamId,
                                        name: newPlayer.name,
                                        number: newNumber
                                    )
                                    playerHistoryRepository.savePlayerHistory(newPlayerHistory.toPlayerHistoryModel())
                                }
                            } else if newNumber != existingPlayer.number {
                                let updatedPlayer = PlayerUiModel(
                                    id: existingPlayer.id,
                                    teamId: existingPlayer.teamId,
                                    teamColor: existingPlayer.teamColor,
                                    teamName: existingPlayer.teamName,
                                    teamPoints: existingPlayer.teamPoints,
                                    teamGoalsDifference: existingPlayer.teamGoalsDifference,
                                    name: existingPlayer.name,
                                    goals: existingPlayer.goals,
                                    assists: existingPlayer.assists,
                                    dribbles: existingPlayer.dribbles,
                                    passes: existingPlayer.passes,
                                    shots: existingPlayer.shots,
                                    saves: existingPlayer.saves,
                                    tackles: existingPlayer.tackles,
                                    yellowCards: existingPlayer.yellowCards,
                                    redCards: existingPlayer.redCards,
                                    number: newNumber
                                )
                                try playerRepository.updatePlayer(updatedPlayer)
                                if let historyPlayer = try playerHistoryRepository.getPlayerHistory(playerId: existingPlayer.id) {
                                    let updatedHistory = PlayerUiModel(
                                        id: historyPlayer.id,
                                        teamId: historyPlayer.teamId,
                                        teamColor: historyPlayer.teamColor,
                                        teamName: historyPlayer.teamName,
                                        teamPoints: historyPlayer.teamPoints,
                                        teamGoalsDifference: historyPlayer.teamGoalsDifference,
                                        name: historyPlayer.name,
                                        goals: historyPlayer.goals,
                                        assists: historyPlayer.assists,
                                        dribbles: historyPlayer.dribbles,
                                        passes: historyPlayer.passes,
                                        shots: historyPlayer.shots,
                                        saves: historyPlayer.saves,
                                        tackles: historyPlayer.tackles,
                                        yellowCards: historyPlayer.yellowCards,
                                        redCards: historyPlayer.redCards,
                                        number: newNumber
                                    )
                                    try playerHistoryRepository.updatePlayerHistory(updatedHistory)
                                }
                            }
                        }
                    } else {
                        // Add new player
                        let newPlayer = PlayerModel(
                            teamId: teamUiModel.id,
                            name: trimmedName,
                            number: newNumber
                        )
                        let _ = playerRepository.savePlayer(newPlayer)

                        if let historyPlayer = try playerHistoryRepository.getPlayerHistory(teamId: newPlayer.teamId, playerName: newPlayer.name) {
                            try playerHistoryRepository.deletePlayerHistory(playerId: historyPlayer.id)

                            let newPlayerHistory = PlayerModel(
                                id: newPlayer.id,
                                teamId: newPlayer.teamId,
                                name: newPlayer.name,
                                goals: historyPlayer.goals,
                                assists: historyPlayer.assists,
                                dribbles: historyPlayer.dribbles,
                                passes: historyPlayer.passes,
                                shots: historyPlayer.shots,
                                saves: historyPlayer.saves,
                                tackles: historyPlayer.tackles,
                                yellowCards: historyPlayer.yellowCards,
                                redCards: historyPlayer.redCards,
                                number: newNumber
                            )
                            playerHistoryRepository.savePlayerHistory(newPlayerHistory.toPlayerHistoryModel())
                        } else {
                            let newPlayerHistory = PlayerModel(
                                id: newPlayer.id,
                                teamId: newPlayer.teamId,
                                name: newPlayer.name,
                                goals: 0,
                                assists: 0,
                                dribbles: 0,
                                passes: 0,
                                shots: 0,
                                saves: 0,
                                tackles: 0,
                                number: newNumber
                            )
                            playerHistoryRepository.savePlayerHistory(newPlayerHistory.toPlayerHistoryModel())
                        }
                    }
                }
            }

            // Update live game with new team names and colors
            if let liveGame = try liveGameRepository.getLiveGame(gameId: gameId) {
                let teams = try teamRepository.getTeams(gameId: gameId)
                let leftTeam = teams.first { $0.id == liveGame.leftTeamId }
                let rightTeam = teams.first { $0.id == liveGame.rightTeamId }

                let updatedLiveGame = LiveGameUiModel(
                    id: liveGame.id,
                    gameId: liveGame.gameId,
                    leftTeamId: liveGame.leftTeamId,
                    leftTeamName: leftTeam?.name ?? liveGame.leftTeamName,
                    leftTeamColor: leftTeam?.color ?? liveGame.leftTeamColor,
                    leftTeamGoals: liveGame.leftTeamGoals,
                    leftTeamWinCount: liveGame.leftTeamWinCount,
                    rightTeamId: liveGame.rightTeamId,
                    rightTeamName: rightTeam?.name ?? liveGame.rightTeamName,
                    rightTeamColor: rightTeam?.color ?? liveGame.rightTeamColor,
                    rightTeamGoals: liveGame.rightTeamGoals,
                    rightTeamWinCount: liveGame.rightTeamWinCount,
                    gameCount: liveGame.gameCount,
                    isLive: liveGame.isLive
                )
                try liveGameRepository.updateLiveGame(updatedLiveGame)
            }

            effect = .closeScreenWithResult
        } catch {
            snackbarMessage = "Error updating game"
        }
    }

    // MARK: - Defaults for empty fields

    /// Default game name, e.g. "Игра 9 декабря", in the app's language.
    var defaultGameName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: UserDefaults.standard.string(forKey: "app_language") ?? "kk-KZ")
        formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        return String(format: NSLocalizedString("game_default_name", comment: ""), formatter.string(from: Date()))
    }

    var defaultTimeText: String { String(defaultTimeInMinutes) }

    /// Each team is named by its color ("Красные"); a repeated color gets a number ("Красные 2").
    var defaultTeamNames: [String] {
        var seen: [String: Int] = [:]
        return teamColors.map { color in
            let name = NSLocalizedString(color.localizationKey, comment: "")
            let count = (seen[name] ?? 0) + 1
            seen[name] = count
            return count == 1 ? name : "\(name) \(count)"
        }
    }

    /// New games aren't blocked by empty fields: most new users left the game or team name empty
    /// and dropped off at the validation message. Names can be changed later in the game's settings.
    private func applyDefaults() {
        if gameNameFieldState.trimmingCharacters(in: .whitespaces).isEmpty {
            gameNameFieldState = defaultGameName
            usedDefaults = true
        }
        if timeInMinuteFieldState.trimmingCharacters(in: .whitespaces).isEmpty {
            timeInMinuteFieldState = defaultTimeText
            usedDefaults = true
        }
        let defaults = defaultTeamNames
        for index in teamNameFields.indices where teamNameFields[index].trimmingCharacters(in: .whitespaces).isEmpty {
            if index < defaults.count {
                teamNameFields[index] = defaults[index]
                usedDefaults = true
            }
        }
        for index in playersTextFields.indices
        where playersTextFields[index].allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            let teamName = index < teamNameFields.count ? teamNameFields[index].trimmingCharacters(in: .whitespaces) : ""
            let playerName = String(format: NSLocalizedString("player_default_name", comment: ""), teamName)
            if playersTextFields[index].isEmpty {
                playersTextFields[index].append(playerName)
                if index < playersNumberFields.count {
                    playersNumberFields[index].append("")
                }
            } else {
                playersTextFields[index][0] = playerName
            }
            usedDefaults = true
        }
    }

    private func checkRequiredFields() -> Bool {
        if gameNameFieldState.isEmpty {
            failValidation(message: "game_name_empty_text", field: "game_name")
            return false
        }
        if timeInMinuteFieldState.isEmpty {
            failValidation(message: "game_time_empty_text", field: "time")
            return false
        }
        if teamNameFields.contains(where: { $0.isEmpty }) {
            failValidation(message: "team_name_empty_text", field: "team_name")
            return false
        }
        return true
    }

    private func failValidation(message key: String, field: String) {
        snackbarMessage = NSLocalizedString(key, comment: "")
        if screenStateType == .add {
            Analytics.shared.track(AnalyticsEvent.addGameValidationFailed, [AnalyticsParam.reason: field])
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

extension GameUiModel {
    func toGameModel() -> GameModel {
        let ruleName: String
        switch gameRule {
        case let rule as GameRuleTeam2:
            ruleName = rule.rawValue
        case let rule as GameRuleTeam3:
            ruleName = rule.rawValue
        case let rule as GameRuleTeam4:
            ruleName = rule.rawValue
        case let rule as GameRuleTeamManual:
            ruleName = rule.rawValue
        default:
            ruleName = ""
        }

        return GameModel(
            name: name,
            format: gameFormat.rawValue,
            teamQuantity: teamQuantity.rawValue,
            rule: ruleName,
            timeInMinutes: timeInMinutes,
            pitchSurface: pitchSurface.rawValue
        )
    }
}

