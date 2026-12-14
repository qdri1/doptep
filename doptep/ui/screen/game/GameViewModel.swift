//
//  GameViewModel.swift
//  doptep
//

import Foundation
import SwiftUI
import Combine
import AVFoundation
import SwiftData
import UIKit

@MainActor
final class GameViewModel: ObservableObject {

    let gameId: UUID
    private let gameRepository: GameRepository
    private let liveGameRepository: LiveGameRepository
    private let teamRepository: TeamRepository
    private let teamHistoryRepository: TeamHistoryRepository
    private let playerRepository: PlayerRepository
    private let playerHistoryRepository: PlayerHistoryRepository
    private let gameHistoryRepository: GameHistoryRepository
    private let audioManager: AudioManager

    @Published var uiState = GameUiState()
    @Published var effect: GameEffect? = nil
    @Published var snackbarMessage: String? = nil
    @Published var timerValue: String = "00:00"

    private var timer: Timer? = nil
    private var timerMillis: Int = 0
    
    private var oldTeamId: UUID {
        get { liveGameRepository.getLastLeftTeamId(gameId: gameId) ?? Self.noTeamId }
        set { liveGameRepository.saveLastLeftTeamId(gameId: gameId, teamId: newValue) }
    }

    private static let noTeamId = UUID()
    private var backgroundDate: Date? = nil
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var billingCancellable: AnyCancellable?

    private var pendingGameDurationSeconds: Int = 0
    private var isGameDeleted = false
    private var teamCreationOrder: [UUID] = []
    private var currentGameActions: [PendingGameAction] = []

    private struct PendingGameAction {
        let teamName: String
        let teamColor: String
        let playerName: String
        let playerNumber: Int?
        let actionType: String
        let elapsedSeconds: Int
    }

    private var isLive: Bool {
        uiState.liveGameUiModel?.isLive ?? false
    }

    private var timeInMinutes: Int {
        uiState.gameUiModel?.timeInMinutes ?? 7
    }

    init(
        gameId: UUID,
        gameRepository: GameRepository,
        liveGameRepository: LiveGameRepository,
        teamRepository: TeamRepository,
        teamHistoryRepository: TeamHistoryRepository,
        playerRepository: PlayerRepository,
        playerHistoryRepository: PlayerHistoryRepository,
        gameHistoryRepository: GameHistoryRepository,
        audioManager: AudioManager
    ) {
        self.gameId = gameId
        self.gameRepository = gameRepository
        self.liveGameRepository = liveGameRepository
        self.teamRepository = teamRepository
        self.teamHistoryRepository = teamHistoryRepository
        self.playerRepository = playerRepository
        self.playerHistoryRepository = playerHistoryRepository
        self.gameHistoryRepository = gameHistoryRepository
        self.audioManager = audioManager
        uiState.billingType = BillingManager.shared.getCurrentBillingType()
        
        fetchGame()
        setupLifecycleObservers()
        observeBillingType()
    }

    /// Keeps the screen in sync when the billing type changes elsewhere while this screen is in the stack
    /// (purchase from the "All results" screen, secret code, RevenueCat update, 1-day access expiry).
    private func observeBillingType() {
        billingCancellable = BillingManager.shared.$billingType
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                // @Published emits before the new value is stored, so read it on the next main-actor turn
                // (explicit @MainActor hop, same as the lifecycle observers above).
                Task { @MainActor [weak self] in
                    self?.updateBillingState()
                }
            }
    }

    private var isGameOpenedTracked = false
    private var isLimitReachedTracked = false
    private var isBillingStateInitialized = false

    deinit {
        lifecycleObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func setupLifecycleObservers() {
        let didEnterBackground = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                if self.timer != nil {
                    self.backgroundDate = Date()
                    self.timer?.invalidate()
                    self.timer = nil
                }
            }
        }

        let willEnterForeground = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                if let bg = self.backgroundDate {
                    let elapsed = Int(Date().timeIntervalSince(bg)) * 1000
                    self.timerMillis = max(0, self.timerMillis - elapsed)
                    self.timerValue = self.formatTime(self.timerMillis)
                    self.backgroundDate = nil
                    self.cancelTimerMilestoneSounds()
                    self.resumeTimer()
                }
            }
        }

        lifecycleObservers = [didEnterBackground, willEnterForeground]
    }

    func send(_ action: GameAction) {
        switch action {
        case .onBackClicked:
            onBackClicked()
        case .onGoBackConfirmationClicked:
            effect = .closeScreen
        case .onDeleteGameConfirmationClicked:
            onDeleteGameConfirmationClicked()
        case .onClearResultsConfirmationClicked:
            onClearResultsConfirmationClicked()
        case .onStartFinishButtonClicked:
            onStartFinishButtonClicked()
        case .onFinishGameConfirmationClicked:
            finishGame()
        case .onTimerClicked:
            onTimerClicked()
        case .onLeftTeamClicked:
            onLeftTeamClicked()
        case .onRightTeamClicked:
            onRightTeamClicked()
        case .onLeftTeamOptionSelected(let option):
            onLeftTeamOptionSelected(option)
        case .onRightTeamOptionSelected(let option):
            onRightTeamOptionSelected(option)
        case .onTeamChangeIconClicked:
            onTeamChangeIconClicked()
        case .onDopClicked:
            trackGameEvent(AnalyticsEvent.soundPlayed, [AnalyticsParam.sound: analyticsValue(GameSounds.dopTep)])
            playDopTepSound()
        case .onLeftTeamChangeClicked(let teamId):
            onLeftTeamChangeClicked(teamId)
        case .onRightTeamChangeClicked(let teamId):
            onRightTeamChangeClicked(teamId)
        case .onOptionPlayersSelected(let teamId, let playerUiModel, let option):
            onOptionPlayersSelected(teamId: teamId, playerUiModel: playerUiModel, option: option)
        case .onOptionPlayersAutoGoalSelected(let teamId):
            onOptionPlayersAutoGoalSelected(teamId: teamId)
        case .onStayTeamSelectionBottomSheetDismissed:
            onStayTeamSelectionBottomSheetDismissed()
        case .onLeftTeamStayClicked:
            onLeftTeamStayClicked()
        case .onRightTeamStayClicked:
            onRightTeamStayClicked()
        case .onSoundClicked(let sound):
            trackGameEvent(AnalyticsEvent.soundPlayed, [AnalyticsParam.sound: analyticsValue(sound)])
            if sound == .dopTep {
                playDopTepSound()
            } else {
                audioManager.playSound(sound.fileName)
            }
        case .onFunctionClicked(let function):
            onFunctionClicked(function)
        case .onPlayerResultClicked(let playerResultUiModel):
            effect = .showPlayerResultBottomSheet(playerResultUiModel: playerResultUiModel)
        case .onSavePlayerResultClicked(let playerResultUiModel, let playerResultValue):
            onSavePlayerResultClicked(playerResultUiModel: playerResultUiModel, value: playerResultValue)
        case .onTeamResultClicked(let teamResultUiModel):
            effect = .showTeamResultBottomSheet(teamResultUiModel: teamResultUiModel)
        case .onSaveTeamResultClicked(let teamResultUiModel, let teamResultValue):
            onSaveTeamResultClicked(teamResultUiModel: teamResultUiModel, value: teamResultValue)
        case .onLiveGameResultClicked(let liveGameResultUiModel):
            if isLive {
                effect = .showLiveGameResultBottomSheet(liveGameResultUiModel: liveGameResultUiModel)
            }
        case .onSaveLiveGameResultClicked(let liveGameResultUiModel, let teamGoalsValue):
            onSaveLiveGameResultClicked(liveGameResultUiModel: liveGameResultUiModel, value: teamGoalsValue)
        case .onLockedBlockClicked(let source):
            if isLive {
                snackbarMessage = NSLocalizedString("open_activation_screen_snackbar_text", comment: "")
            } else {
                effect = .openPaywall(source: source)
            }
        case .onPremiumBadgeClicked:
            effect = .openActivatedScreen
        }
    }

    private func fetchGame() {
        Task {
            do {
                guard let gameUiModel = try gameRepository.getGame(id: gameId) else { return }

                let teams = try teamRepository.getTeams(gameId: gameId)
                teamCreationOrder = teams.map(\.id)
                let teamList = teams
                    .sorted { lhs, rhs in
                        if lhs.points != rhs.points { return lhs.points > rhs.points }
                        if lhs.goalsDifference != rhs.goalsDifference { return lhs.goalsDifference > rhs.goalsDifference }
                        return lhs.name < rhs.name
                    }

                var playerList: [PlayerUiModel] = []
                for team in teamList {
                    let players = try playerRepository.getPlayers(teamId: team.id)
                    playerList.append(contentsOf: players)
                }
                playerList.sort { lhs, rhs in
                    if lhs.goals != rhs.goals { return lhs.goals > rhs.goals }
                    if lhs.assists != rhs.assists { return lhs.assists > rhs.assists }
                    if lhs.saves != rhs.saves { return lhs.saves > rhs.saves }
                    let lhsOther = lhs.tackles + lhs.dribbles + lhs.shots + lhs.passes
                    let rhsOther = rhs.tackles + rhs.dribbles + rhs.shots + rhs.passes
                    if lhsOther != rhsOther { return lhsOther > rhsOther }
                    if lhs.redCards != rhs.redCards { return lhs.redCards < rhs.redCards }
                    if lhs.yellowCards != rhs.yellowCards { return lhs.yellowCards < rhs.yellowCards }
                    if lhs.teamPoints != rhs.teamPoints { return lhs.teamPoints > rhs.teamPoints }
                    if lhs.teamGoalsDifference != rhs.teamGoalsDifference { return lhs.teamGoalsDifference > rhs.teamGoalsDifference }
                    if lhs.teamName != rhs.teamName { return lhs.teamName < rhs.teamName }
                    let lhsNumber = lhs.number ?? Int.min
                    let rhsNumber = rhs.number ?? Int.min
                    if lhsNumber != rhsNumber { return lhsNumber < rhsNumber }
                    return lhs.name < rhs.name
                }

                let liveGameUiModel = try liveGameRepository.getLiveGame(gameId: gameId)

                uiState.gameUiModel = gameUiModel
                uiState.teamUiModelList = teamList
                uiState.playerUiModelList = playerList
                uiState.liveGameUiModel = liveGameUiModel
                setNextPlayingTeamsUiModelList()

                updateBillingState()
                setTimerValue()
                if !isGameOpenedTracked {
                    isGameOpenedTracked = true
                    trackGameEvent(AnalyticsEvent.gameOpened, [
                        AnalyticsParam.matchesPlayed: liveGameUiModel?.gameCount,
                        AnalyticsParam.limited: uiState.uiLimited,
                    ])
                }
            } catch {
                snackbarMessage = "Error loading game"
            }
        }
    }

    private func setTimerValue() {
        if isLive {
            let savedValue = liveGameRepository.getTimerValue(gameId: gameId)
            timerMillis = savedValue > 0 ? savedValue : timeInMinutes * 60 * 1000
        } else {
            timerMillis = timeInMinutes * 60 * 1000
        }
        timerValue = formatTime(timerMillis)
    }

    // MARK: - Language-dependent sounds

    private var isKazakhLanguage: Bool {
        let language = UserDefaults.standard.string(forKey: "app_language") ?? "kk-KZ"
        return language == "kk-KZ" || language == "kk"
    }

    private var isEnglishLanguage: Bool {
        let language = UserDefaults.standard.string(forKey: "app_language") ?? "kk-KZ"
        return language.hasPrefix("en")
    }

    private var minutaSoundName: String {
        if isKazakhLanguage { return "oiynnyn_aiaktaluyna_1_minut_kaldy" }
        if isEnglishLanguage { return "one_minute_remaining" }
        return "minuta"
    }

    private var doAutaSoundName: String {
        if isKazakhLanguage { return "autka_dein_oinaimyz" }
        if isEnglishLanguage { return "play_continues_until_ball_goes_out" }
        return "do_auta"
    }

    private var finishMatchSoundName: String {
        if isKazakhLanguage { return "oiyn_aiaktaldy" }
        if isEnglishLanguage { return "full_time" }
        return "finish"
    }

    private var assistSoundName: String {
        if isKazakhLanguage { return "kandai_galamat_pas_jane_gol" }
        if isEnglishLanguage { return GameSounds.girlsApplause.fileName }
        return "toni_kross_pass"
    }

    private var saveSoundName: String {
        if isKazakhLanguage { return "goal_save" }
        if isEnglishLanguage { return "what_a_save" }
        return "kakoi_save"
    }

    private var dribbleSoundName: String {
        isKazakhLanguage ? GameSounds.bilgeninIstepJatyr.fileName : GameSounds.girlsApplause.fileName
    }

    private func playGoalSound() {
        let sounds: [String]
        if isKazakhLanguage {
            sounds = ["oooi_kandai_gol", "suiii_full", "gol_gol_gol", "satpayev_gol", "sharip_gol_gol", "sound_goal_fans"]
        } else if isEnglishLanguage {
            sounds = ["suiii_full", "gol_gol_gol", "sound_goal_fans"]
        } else {
            sounds = ["suiii_full", "gol_gol_gol", "satpayev_gol", "sharip_gol_gol", "sound_goal_fans"]
        }
        if let sound = sounds.randomElement() {
            audioManager.playSound(sound)
        }
    }

    private func playDopTepSound() {
        let sounds = ["sound_dop_tep_1", "sound_dop_tep_2", "sound_dop_tep_3", "sound_dop_tep_4"]
        if let sound = sounds.randomElement() {
            audioManager.playSound(sound)
        }
    }

    private func formatTime(_ millis: Int) -> String {
        let totalSeconds = millis / 1000
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func onBackClicked() {
        if isLive {
            effect = .showGoBackConfirmationBottomSheet
        } else {
            effect = .closeScreen
        }
    }

    private func onDeleteGameConfirmationClicked() {
        isGameDeleted = true
        stopTimer()
        Task {
            do {
                try gameHistoryRepository.deleteGameHistory(gameId: gameId)
                try teamRepository.deleteTeams(gameId: gameId)
                try teamHistoryRepository.deleteTeamsHistories(gameId: gameId)
                try liveGameRepository.deleteLiveGame(gameId: gameId)
                try gameRepository.deleteGame(id: gameId)
                try gameRepository.saveContext()
                liveGameRepository.clearGameData(gameId: gameId)
                HiddenColumnsStorage.clear(gameId: gameId)
                effect = .closeScreenWithResult
            } catch {
                snackbarMessage = "Error deleting game"
            }
        }
    }

    private func onClearResultsConfirmationClicked() {
        Task {
            do {
                let teams = try teamRepository.getTeams(gameId: gameId)
                for team in teams {
                    let clearedTeam = TeamUiModel(
                        id: team.id,
                        gameId: team.gameId,
                        name: team.name,
                        color: team.color,
                        games: 0, wins: 0, draws: 0, loses: 0,
                        goals: 0, conceded: 0, points: 0
                    )
                    try teamRepository.updateTeam(clearedTeam)

                    let players = try playerRepository.getPlayers(teamId: team.id)
                    for player in players {
                        let clearedPlayer = PlayerUiModel(
                            id: player.id,
                            teamId: player.teamId,
                            teamColor: player.teamColor,
                            teamName: player.teamName,
                            teamPoints: 0,
                            teamGoalsDifference: 0,
                            name: player.name,
                            goals: 0, assists: 0, dribbles: 0,
                            passes: 0, shots: 0, saves: 0,
                            tackles: 0,
                            yellowCards: 0, redCards: 0,
                            number: player.number
                        )
                        try playerRepository.updatePlayer(clearedPlayer)
                    }
                }

                if let liveGame = uiState.liveGameUiModel {
                    let firstTeam = teams.first
                    let secondTeam = teams.dropFirst().first
                    let clearedLiveGame = LiveGameUiModel(
                        id: liveGame.id,
                        gameId: liveGame.gameId,
                        leftTeamId: firstTeam?.id ?? liveGame.leftTeamId,
                        leftTeamName: firstTeam?.name ?? liveGame.leftTeamName,
                        leftTeamColor: firstTeam?.color ?? liveGame.leftTeamColor,
                        leftTeamGoals: 0,
                        leftTeamWinCount: 0,
                        rightTeamId: secondTeam?.id ?? liveGame.rightTeamId,
                        rightTeamName: secondTeam?.name ?? liveGame.rightTeamName,
                        rightTeamColor: secondTeam?.color ?? liveGame.rightTeamColor,
                        rightTeamGoals: 0,
                        rightTeamWinCount: 0,
                        gameCount: 0,
                        isLive: false
                    )
                    try liveGameRepository.updateLiveGame(clearedLiveGame)
                }
                liveGameRepository.clearLastLeftTeamId(gameId: gameId)
                liveGameRepository.clearTeamOrder(gameId: gameId)
                liveGameRepository.clearRoundRobinStart(gameId: gameId)

                try gameHistoryRepository.deleteGameHistory(gameId: gameId)
                currentGameActions.removeAll()
                fetchGame()
            } catch {
                snackbarMessage = "Error clearing results"
            }
        }
    }

    private func onStartFinishButtonClicked() {
        guard let liveGame = uiState.liveGameUiModel else { return }

        if !liveGame.isLive {
            startGame(liveGame)
        } else {
            effect = .showFinishGameConfirmationBottomSheet
        }
    }

    private func startGame(_ liveGame: LiveGameUiModel) {
        trackGameEvent(AnalyticsEvent.matchStarted, [
            AnalyticsParam.matchNumber: liveGame.gameCount + 1,
            AnalyticsParam.limited: uiState.uiLimited,
        ])
        if SoundSettingsStorage.isEnabled(.startMatch) {
            audioManager.playSound("start_match")
        }
        currentGameActions.removeAll()
        startTimer()

        Task {
            do {
                let updatedLiveGame = liveGame.updating(isLive: true)
                try liveGameRepository.updateLiveGame(updatedLiveGame)
                try gameRepository.updateModifiedTime(id: gameId)
                uiState.liveGameUiModel = updatedLiveGame
            } catch {
                snackbarMessage = "Error starting game"
            }
        }
    }

    private func finishGame() {
        if SoundSettingsStorage.isEnabled(.finishMatch) {
            audioManager.playSound(finishMatchSoundName)
        }
        pendingGameDurationSeconds = currentElapsedSeconds()
        if let liveGame = uiState.liveGameUiModel {
            let hasWinner = liveGame.leftTeamGoals != liveGame.rightTeamGoals
            trackGameEvent(AnalyticsEvent.matchFinished, [
                AnalyticsParam.matchNumber: liveGame.gameCount + 1,
                AnalyticsParam.result: hasWinner ? "win" : "draw",
                AnalyticsParam.durationSec: pendingGameDurationSeconds,
                AnalyticsParam.limited: uiState.uiLimited,
            ])
        }
        resetTimer()

        guard let gameUiModel = uiState.gameUiModel,
              let liveGame = uiState.liveGameUiModel else { return }

        Task {
            do {
                switch gameUiModel.teamQuantity {
                case .team2:
                    try await finishTeam2Game(gameUiModel: gameUiModel, liveGame: liveGame)
                case .team3:
                    try await finishTeam3Game(gameUiModel: gameUiModel, liveGame: liveGame)
                case .team4:
                    try await finishTeam4Game(gameUiModel: gameUiModel, liveGame: liveGame)
                case .team5, .team6, .team7, .team8, .team9, .team10, .team11, .team12:
                    try await finishManualGame(liveGame: liveGame)
                }
                try await updateTeamsBlock()
                try await updatePlayersBlock()
                try await updateLiveGameBlock()
                try gameRepository.saveContext()
            } catch {
                snackbarMessage = "Error finishing game"
            }
        }
    }

    private func finishTeam2Game(gameUiModel: GameUiModel, liveGame: LiveGameUiModel) async throws {
        saveGameHistory(liveGame)
        guard let rule = gameUiModel.gameRule as? GameRuleTeam2 else { return }

        switch rule {
        case .afterTimeChangeSide:
            let updatedLiveGame = LiveGameUiModel(
                id: liveGame.id,
                gameId: liveGame.gameId,
                leftTeamId: liveGame.rightTeamId,
                leftTeamName: liveGame.rightTeamName,
                leftTeamColor: liveGame.rightTeamColor,
                leftTeamGoals: liveGame.rightTeamGoals,
                leftTeamWinCount: 0,
                rightTeamId: liveGame.leftTeamId,
                rightTeamName: liveGame.leftTeamName,
                rightTeamColor: liveGame.leftTeamColor,
                rightTeamGoals: liveGame.leftTeamGoals,
                rightTeamWinCount: 0,
                gameCount: liveGame.gameCount + 1,
                isLive: false
            )
            try liveGameRepository.updateLiveGame(updatedLiveGame)

        case .afterTimeStaySide:
            let updatedLiveGame = liveGame.updating(
                gameCount: liveGame.gameCount + 1,
                isLive: false
            )
            try liveGameRepository.updateLiveGame(updatedLiveGame)
        }
    }

    private func finishTeam3Game(gameUiModel: GameUiModel, liveGame: LiveGameUiModel) async throws {
        saveGameHistory(liveGame)
        guard let rule = gameUiModel.gameRule as? GameRuleTeam3 else { return }
        let ids = [liveGame.leftTeamId, liveGame.rightTeamId]

        switch rule {
        case .only2Games:
            if liveGame.isLeftTeamWin {
                try await updateLeftTeamWin(liveGame: liveGame)
            } else if liveGame.isRightTeamWin {
                try await updateRightTeamWin(liveGame: liveGame)
            } else {
                try await updateTeamsDraw(liveGame: liveGame)
            }
            if let nextTeam = findNextTeam(excludingIds: ids) {
                if liveGame.leftTeamWinCount > liveGame.rightTeamWinCount {
                    try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
                } else {
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            }

        case .winnerStay3:
            try await finishGameRuleTeam3WinnerStay(liveGame: liveGame, ids: ids, winCount: 2)
        case .winnerStay4:
            try await finishGameRuleTeam3WinnerStay(liveGame: liveGame, ids: ids, winCount: 3)
        case .winnerStayUnlimited:
            if liveGame.isLeftTeamWin {
                try await updateLeftTeamWin(liveGame: liveGame)
                if let nextTeam = findNextTeam(excludingIds: ids) {
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            } else if liveGame.isRightTeamWin {
                try await updateRightTeamWin(liveGame: liveGame)
                if let nextTeam = findNextTeam(excludingIds: ids) {
                    try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            } else {
                try await updateTeamsDraw(liveGame: liveGame)
                try await updateLiveGameRuleTeam3WhenDraw(liveGame: liveGame, ids: ids)
            }
        }
    }

    /// 5+ teams (tournament format): only records the result. Teams stay on the pitch
    /// until the user changes them manually via the team change dropdown.
    private func finishManualGame(liveGame: LiveGameUiModel) async throws {
        saveGameHistory(liveGame)
        if liveGame.isLeftTeamWin {
            try await updateLeftTeamWin(liveGame: liveGame)
        } else if liveGame.isRightTeamWin {
            try await updateRightTeamWin(liveGame: liveGame)
        } else {
            try await updateTeamsDraw(liveGame: liveGame)
        }
        let updatedLiveGame = liveGame.updating(
            leftTeamGoals: 0,
            leftTeamWinCount: 0,
            rightTeamGoals: 0,
            rightTeamWinCount: 0,
            gameCount: liveGame.gameCount + 1,
            isLive: false
        )
        try liveGameRepository.updateLiveGame(updatedLiveGame)
    }

    private func finishTeam4Game(gameUiModel: GameUiModel, liveGame: LiveGameUiModel) async throws {
        saveGameHistory(liveGame)
        guard let rule = gameUiModel.gameRule as? GameRuleTeam4 else { return }
        let ids = [liveGame.leftTeamId, liveGame.rightTeamId, oldTeamId]

        switch rule {
        case .only2Games:
            if liveGame.isLeftTeamWin {
                try await updateLeftTeamWin(liveGame: liveGame)
            } else if liveGame.isRightTeamWin {
                try await updateRightTeamWin(liveGame: liveGame)
            } else {
                try await updateTeamsDraw(liveGame: liveGame)
            }
            if let step = nextTeam4Only2GamesStep(team4Rotation(from: liveGame)) {
                if step.isLeftTeamLeaving {
                    oldTeamId = liveGame.leftTeamId
                    try await updateLiveGameLeftTeam(nextTeam: step.nextTeam, liveGame: liveGame)
                } else {
                    oldTeamId = liveGame.rightTeamId
                    try await updateLiveGameRightTeam(nextTeam: step.nextTeam, liveGame: liveGame)
                }
            }

        case .roundRobin:
            if liveGame.isLeftTeamWin {
                try await updateLeftTeamWin(liveGame: liveGame)
            } else if liveGame.isRightTeamWin {
                try await updateRightTeamWin(liveGame: liveGame)
            } else {
                try await updateTeamsDraw(liveGame: liveGame)
            }
            if let pair = team4RoundRobinPair(gameIndex: liveGame.gameCount + 1) {
                try await updateLiveGameTeams(leftTeam: pair.left, rightTeam: pair.right, liveGame: liveGame)
            }

        case .winnerStay3:
            try await finishGameRuleTeam4WinnerStay(liveGame: liveGame, ids: ids, winCount: 2)
        case .winnerStay4:
            try await finishGameRuleTeam4WinnerStay(liveGame: liveGame, ids: ids, winCount: 3)
        case .winnerStay5:
            try await finishGameRuleTeam4WinnerStay(liveGame: liveGame, ids: ids, winCount: 4)
        case .winnerStay6:
            try await finishGameRuleTeam4WinnerStay(liveGame: liveGame, ids: ids, winCount: 5)
        case .winnerStayUnlimited:
            if liveGame.isLeftTeamWin {
                try await updateLeftTeamWin(liveGame: liveGame)
                if let nextTeam = findNextTeam(excludingIds: ids) {
                    oldTeamId = liveGame.rightTeamId
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            } else if liveGame.isRightTeamWin {
                try await updateRightTeamWin(liveGame: liveGame)
                if let nextTeam = findNextTeam(excludingIds: ids) {
                    oldTeamId = liveGame.leftTeamId
                    try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            } else {
                try await updateTeamsDraw(liveGame: liveGame)
                try await updateLiveGameRuleTeam4WhenDraw(liveGame: liveGame)
            }
        }
    }

    private func finishGameRuleTeam3WinnerStay(liveGame: LiveGameUiModel, ids: [UUID], winCount: Int) async throws {
        if liveGame.isLeftTeamWin {
            try await updateLeftTeamWin(liveGame: liveGame)
            if let nextTeam = findNextTeam(excludingIds: ids) {
                if liveGame.leftTeamWinCount >= winCount {
                    try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
                } else {
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            }
        } else if liveGame.isRightTeamWin {
            try await updateRightTeamWin(liveGame: liveGame)
            if let nextTeam = findNextTeam(excludingIds: ids) {
                if liveGame.rightTeamWinCount >= winCount {
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                } else {
                    try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            }
        } else {
            try await updateTeamsDraw(liveGame: liveGame)
            try await updateLiveGameRuleTeam3WhenDraw(liveGame: liveGame, ids: ids)
        }
    }

    private func finishGameRuleTeam4WinnerStay(liveGame: LiveGameUiModel, ids: [UUID], winCount: Int) async throws {
        if liveGame.isLeftTeamWin {
            try await updateLeftTeamWin(liveGame: liveGame)
            if let nextTeam = findNextTeam(excludingIds: ids) {
                if liveGame.leftTeamWinCount >= winCount {
                    oldTeamId = liveGame.leftTeamId
                    try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
                } else {
                    oldTeamId = liveGame.rightTeamId
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            }
        } else if liveGame.isRightTeamWin {
            try await updateRightTeamWin(liveGame: liveGame)
            if let nextTeam = findNextTeam(excludingIds: ids) {
                if liveGame.rightTeamWinCount >= winCount {
                    oldTeamId = liveGame.rightTeamId
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                } else {
                    oldTeamId = liveGame.leftTeamId
                    try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
                }
            }
        } else {
            try await updateTeamsDraw(liveGame: liveGame)
            try await updateLiveGameRuleTeam4WhenDraw(liveGame: liveGame)
        }
    }

    private func updateLiveGameRuleTeam3WhenDraw(liveGame: LiveGameUiModel, ids: [UUID]) async throws {
        if let nextTeam = findNextTeam(excludingIds: ids) {
            if liveGame.leftTeamWinCount > liveGame.rightTeamWinCount {
                try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
            } else if liveGame.leftTeamWinCount < liveGame.rightTeamWinCount {
                try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
            } else {
                effect = .showStayTeamSelectionBottomSheet
            }
        }
    }

    private func updateLiveGameRuleTeam4WhenDraw(liveGame: LiveGameUiModel) async throws {
        let nextTeams = uiState.teamUiModelList.filter {
            $0.id != liveGame.leftTeamId && $0.id != liveGame.rightTeamId
        }

        let newTeam: TeamUiModel?
        let oldTeam: TeamUiModel?

        if oldTeamId == nextTeams.first?.id {
            newTeam = nextTeams.count > 1 ? nextTeams[1] : nil
            oldTeam = nextTeams.first
        } else if oldTeamId == (nextTeams.count > 1 ? nextTeams[1] : nil)?.id {
            newTeam = nextTeams.first
            oldTeam = nextTeams.count > 1 ? nextTeams[1] : nil
        } else {
            newTeam = nextTeams.first
            oldTeam = nextTeams.count > 1 ? nextTeams[1] : nil
        }

        if let newTeam, let oldTeam {
            oldTeamId = liveGame.leftTeamWinCount > liveGame.rightTeamWinCount
                ? liveGame.leftTeamId
                : liveGame.rightTeamId
            try await updateLiveGameBothTeam(newTeam: newTeam, oldTeam: oldTeam, liveGame: liveGame)
        }
    }

    private func updateLiveGameBothTeam(newTeam: TeamUiModel, oldTeam: TeamUiModel, liveGame: LiveGameUiModel) async throws {
        let updated = LiveGameUiModel(
            id: liveGame.id,
            gameId: liveGame.gameId,
            leftTeamId: newTeam.id,
            leftTeamName: newTeam.name,
            leftTeamColor: newTeam.color,
            leftTeamGoals: 0,
            leftTeamWinCount: 0,
            rightTeamId: oldTeam.id,
            rightTeamName: oldTeam.name,
            rightTeamColor: oldTeam.color,
            rightTeamGoals: 0,
            rightTeamWinCount: 1,
            gameCount: liveGame.gameCount + 1,
            isLive: false
        )
        try liveGameRepository.updateLiveGame(updated)
    }

    private func findNextTeam(excludingIds: [UUID]) -> TeamUiModel? {
        uiState.teamUiModelList.first { !excludingIds.contains($0.id) }
    }

    private func updateLiveGameLeftTeam(nextTeam: TeamUiModel, liveGame: LiveGameUiModel) async throws {
        let updated = LiveGameUiModel(
            id: liveGame.id,
            gameId: liveGame.gameId,
            leftTeamId: nextTeam.id,
            leftTeamName: nextTeam.name,
            leftTeamColor: nextTeam.color,
            leftTeamGoals: 0,
            leftTeamWinCount: 0,
            rightTeamId: liveGame.rightTeamId,
            rightTeamName: liveGame.rightTeamName,
            rightTeamColor: liveGame.rightTeamColor,
            rightTeamGoals: 0,
            rightTeamWinCount: liveGame.rightTeamWinCount + 1,
            gameCount: liveGame.gameCount + 1,
            isLive: false
        )
        try liveGameRepository.updateLiveGame(updated)
    }

    private func updateLiveGameRightTeam(nextTeam: TeamUiModel, liveGame: LiveGameUiModel) async throws {
        let updated = LiveGameUiModel(
            id: liveGame.id,
            gameId: liveGame.gameId,
            leftTeamId: liveGame.leftTeamId,
            leftTeamName: liveGame.leftTeamName,
            leftTeamColor: liveGame.leftTeamColor,
            leftTeamGoals: 0,
            leftTeamWinCount: liveGame.leftTeamWinCount + 1,
            rightTeamId: nextTeam.id,
            rightTeamName: nextTeam.name,
            rightTeamColor: nextTeam.color,
            rightTeamGoals: 0,
            rightTeamWinCount: 0,
            gameCount: liveGame.gameCount + 1,
            isLive: false
        )
        try liveGameRepository.updateLiveGame(updated)
    }

    private func updateLeftTeamWin(liveGame: LiveGameUiModel) async throws {
        if let winnerTeam = uiState.teamUiModelList.first(where: { $0.id == liveGame.leftTeamId }) {
            let updated = TeamUiModel(
                id: winnerTeam.id,
                gameId: winnerTeam.gameId,
                name: winnerTeam.name,
                color: winnerTeam.color,
                games: winnerTeam.games + 1,
                wins: winnerTeam.wins + 1,
                draws: winnerTeam.draws,
                loses: winnerTeam.loses,
                goals: winnerTeam.goals + liveGame.leftTeamGoals,
                conceded: winnerTeam.conceded + liveGame.rightTeamGoals,
                points: winnerTeam.points + 3
            )
            try teamRepository.updateTeam(updated)
            
            if let model = try teamHistoryRepository.getTeamHistoryEntity(teamId: updated.id) {
                model.games = model.games + 1
                model.wins = model.wins + 1
                model.goals = model.goals + liveGame.leftTeamGoals
                model.conceded = model.conceded + liveGame.rightTeamGoals
                model.points = model.points + 3
            }
        }
        if let loserTeam = uiState.teamUiModelList.first(where: { $0.id == liveGame.rightTeamId }) {
            let updated = TeamUiModel(
                id: loserTeam.id,
                gameId: loserTeam.gameId,
                name: loserTeam.name,
                color: loserTeam.color,
                games: loserTeam.games + 1,
                wins: loserTeam.wins,
                draws: loserTeam.draws,
                loses: loserTeam.loses + 1,
                goals: loserTeam.goals + liveGame.rightTeamGoals,
                conceded: loserTeam.conceded + liveGame.leftTeamGoals,
                points: loserTeam.points
            )
            try teamRepository.updateTeam(updated)
            
            if let model = try teamHistoryRepository.getTeamHistoryEntity(teamId: updated.id) {
                model.games = model.games + 1
                model.loses = model.loses + 1
                model.goals = model.goals + liveGame.rightTeamGoals
                model.conceded = model.conceded + liveGame.leftTeamGoals
            }
        }
    }

    private func updateRightTeamWin(liveGame: LiveGameUiModel) async throws {
        if let winnerTeam = uiState.teamUiModelList.first(where: { $0.id == liveGame.rightTeamId }) {
            let updated = TeamUiModel(
                id: winnerTeam.id,
                gameId: winnerTeam.gameId,
                name: winnerTeam.name,
                color: winnerTeam.color,
                games: winnerTeam.games + 1,
                wins: winnerTeam.wins + 1,
                draws: winnerTeam.draws,
                loses: winnerTeam.loses,
                goals: winnerTeam.goals + liveGame.rightTeamGoals,
                conceded: winnerTeam.conceded + liveGame.leftTeamGoals,
                points: winnerTeam.points + 3
            )
            try teamRepository.updateTeam(updated)
            
            if let model = try teamHistoryRepository.getTeamHistoryEntity(teamId: updated.id) {
                model.games = model.games + 1
                model.wins = model.wins + 1
                model.goals = model.goals + liveGame.rightTeamGoals
                model.conceded = model.conceded + liveGame.leftTeamGoals
                model.points = model.points + 3
            }
        }
        if let loserTeam = uiState.teamUiModelList.first(where: { $0.id == liveGame.leftTeamId }) {
            let updated = TeamUiModel(
                id: loserTeam.id,
                gameId: loserTeam.gameId,
                name: loserTeam.name,
                color: loserTeam.color,
                games: loserTeam.games + 1,
                wins: loserTeam.wins,
                draws: loserTeam.draws,
                loses: loserTeam.loses + 1,
                goals: loserTeam.goals + liveGame.leftTeamGoals,
                conceded: loserTeam.conceded + liveGame.rightTeamGoals,
                points: loserTeam.points
            )
            try teamRepository.updateTeam(updated)
            
            if let model = try teamHistoryRepository.getTeamHistoryEntity(teamId: updated.id) {
                model.games = model.games + 1
                model.loses = model.loses + 1
                model.goals = model.goals + liveGame.leftTeamGoals
                model.conceded = model.conceded + liveGame.rightTeamGoals
            }
        }
    }

    private func updateTeamsDraw(liveGame: LiveGameUiModel) async throws {
        for teamId in [liveGame.leftTeamId, liveGame.rightTeamId] {
            if let team = uiState.teamUiModelList.first(where: { $0.id == teamId }) {
                let isLeft = teamId == liveGame.leftTeamId
                let updated = TeamUiModel(
                    id: team.id,
                    gameId: team.gameId,
                    name: team.name,
                    color: team.color,
                    games: team.games + 1,
                    wins: team.wins,
                    draws: team.draws + 1,
                    loses: team.loses,
                    goals: team.goals + (isLeft ? liveGame.leftTeamGoals : liveGame.rightTeamGoals),
                    conceded: team.conceded + (isLeft ? liveGame.rightTeamGoals : liveGame.leftTeamGoals),
                    points: team.points + 1
                )
                try teamRepository.updateTeam(updated)
                
                if let model = try teamHistoryRepository.getTeamHistoryEntity(teamId: updated.id) {
                    model.games = model.games + 1
                    model.draws = model.draws + 1
                    model.goals = model.goals + (isLeft ? liveGame.leftTeamGoals : liveGame.rightTeamGoals)
                    model.conceded = model.conceded + (isLeft ? liveGame.rightTeamGoals : liveGame.leftTeamGoals)
                    model.points = model.points + 1
                }
            }
        }
    }

    private func updateLiveGameBlock() async throws {
        uiState.liveGameUiModel = try liveGameRepository.getLiveGame(gameId: gameId)
        setNextPlayingTeamsUiModelList()
        updateBillingState()
    }

    func updateBillingState() {
        let billingType = BillingManager.shared.getCurrentBillingType()
        let teamQuantity = uiState.gameUiModel?.teamQuantity
        let gameCount = uiState.liveGameUiModel?.gameCount ?? 0
        let wasLimited = uiState.uiLimited
        let isBillingTypeChanged = uiState.billingType != billingType
        uiState.billingType = billingType
        let uiLimited: Bool
        if billingType == .limited {
            if teamQuantity == .team2 {
                uiLimited = gameCount >= 1
            } else {
                uiLimited = gameCount >= 5
            }
        } else {
            uiLimited = false
        }
        uiState.uiLimited = uiLimited
        if uiLimited && !isLimitReachedTracked && !isBillingTypeChanged {
            isLimitReachedTracked = true
            trackGameEvent(AnalyticsEvent.limitReached, [
                AnalyticsParam.matchesPlayed: gameCount,
            ])
        }
        
        if isBillingStateInitialized && !wasLimited && uiLimited && !isBillingTypeChanged {
            showLimitPaywall()
        }
        if uiState.liveGameUiModel != nil {
            isBillingStateInitialized = true
        }
    }

    private func showLimitPaywall() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            self.effect = .openLimitPaywall
        }
    }

    private func setNextPlayingTeamsUiModelList() {
        guard let gameUiModel = uiState.gameUiModel else { return }

        switch gameUiModel.teamQuantity {
        case .team2:
            break
        case .team3:
            guard let rule = gameUiModel.gameRule as? GameRuleTeam3 else { return }
            switch rule {
            case .only2Games:
                setTeam3Only2GamesNextPlayingTeams()
            case .winnerStay3:
                uiState.nextPlayingTeamsUiModelList = []
            case .winnerStay4:
                uiState.nextPlayingTeamsUiModelList = []
            case .winnerStayUnlimited:
                uiState.nextPlayingTeamsUiModelList = []
            }
        case .team4:
            guard let liveGame = uiState.liveGameUiModel else { break }
            let restTeams = uiState.teamUiModelList.filter {
                $0.id != liveGame.leftTeamId && $0.id != liveGame.rightTeamId
            }
            uiState.restTeamUiModelList = restTeams.sorted { ($0.id == oldTeamId ? 1 : 0) < ($1.id == oldTeamId ? 1 : 0) }
            switch gameUiModel.gameRule as? GameRuleTeam4 {
            case .only2Games:
                uiState.nextPlayingTeamsUiModelList = team4Only2GamesNextPlayingTeams(liveGame: liveGame)
            case .roundRobin:
                uiState.nextPlayingTeamsUiModelList = team4RoundRobinNextPlayingTeams(liveGame: liveGame)
            default:
                uiState.nextPlayingTeamsUiModelList = []
            }
        case .team5, .team6, .team7, .team8, .team9, .team10, .team11, .team12:
            // Manual mode: no rotation, so there is no queue to show under the scoreboard.
            uiState.restTeamUiModelList = []
            uiState.nextPlayingTeamsUiModelList = []
        }
    }

    private static let team4RoundRobinSchedule: [(Int, Int)] = [
        (0, 1), (2, 3), (0, 3), (1, 2), (0, 2), (1, 3),
        (1, 0), (3, 2), (3, 0), (2, 1), (2, 0), (3, 1)
    ]

    private func team4Order() -> [TeamUiModel] {
        let teams = uiState.teamUiModelList
        let creationOrder = teamCreationOrder.compactMap { id in teams.first { $0.id == id } }
        guard let savedIds = liveGameRepository.getTeamOrder(gameId: gameId) else { return creationOrder }
        let savedOrder = savedIds.compactMap { id in teams.first { $0.id == id } }
        let isValid = savedOrder.count == teams.count && Set(savedOrder.map(\.id)).count == teams.count
        return isValid ? savedOrder : creationOrder
    }

    private func restartTeam4RoundRobinCycle(liveGame: LiveGameUiModel) {
        guard (uiState.gameUiModel?.gameRule as? GameRuleTeam4) == .roundRobin else { return }
        let order = team4Order().map(\.id)
        guard order.count == 4, liveGame.leftTeamId != liveGame.rightTeamId else { return }
        let otherTeamIds = order.filter { $0 != liveGame.leftTeamId && $0 != liveGame.rightTeamId }
        let newOrder = [liveGame.leftTeamId, liveGame.rightTeamId] + otherTeamIds
        guard newOrder.count == 4 else { return }
        liveGameRepository.saveTeamOrder(gameId: gameId, teamIds: newOrder)
        liveGameRepository.saveRoundRobinStart(gameId: gameId, gameCount: liveGame.gameCount)
    }

    private func team4RoundRobinPair(gameIndex: Int) -> (left: TeamUiModel, right: TeamUiModel)? {
        let teams = team4Order()
        let schedule = Self.team4RoundRobinSchedule
        let offset = gameIndex - liveGameRepository.getRoundRobinStart(gameId: gameId)
        let cycleIndex = ((offset % schedule.count) + schedule.count) % schedule.count
        let (leftIndex, rightIndex) = schedule[cycleIndex]
        guard teams.indices.contains(leftIndex), teams.indices.contains(rightIndex) else { return nil }
        return (teams[leftIndex], teams[rightIndex])
    }

    private func team4RoundRobinNextPlayingTeams(liveGame: LiveGameUiModel) -> [NextPlayingTeamsUiModel] {
        (1...2).compactMap { offset in
            team4RoundRobinPair(gameIndex: liveGame.gameCount + offset).map {
                NextPlayingTeamsUiModel(leftTeam: $0.left, rightTeam: $0.right)
            }
        }
    }

    private func updateLiveGameTeams(leftTeam: TeamUiModel, rightTeam: TeamUiModel, liveGame: LiveGameUiModel) async throws {
        let updated = LiveGameUiModel(
            id: liveGame.id,
            gameId: liveGame.gameId,
            leftTeamId: leftTeam.id,
            leftTeamName: leftTeam.name,
            leftTeamColor: leftTeam.color,
            leftTeamGoals: 0,
            leftTeamWinCount: 0,
            rightTeamId: rightTeam.id,
            rightTeamName: rightTeam.name,
            rightTeamColor: rightTeam.color,
            rightTeamGoals: 0,
            rightTeamWinCount: 0,
            gameCount: liveGame.gameCount + 1,
            isLive: false
        )
        try liveGameRepository.updateLiveGame(updated)
    }

    private struct Team4Rotation {
        let leftTeamId: UUID
        let leftGamesInRow: Int
        let rightTeamId: UUID
        let rightGamesInRow: Int
        let gameCount: Int
        let lastLeftTeamId: UUID?
    }

    private struct Team4RotationStep {
        let isLeftTeamLeaving: Bool
        let nextTeam: TeamUiModel
        let rotation: Team4Rotation
    }

    private func team4Rotation(from liveGame: LiveGameUiModel) -> Team4Rotation {
        Team4Rotation(
            leftTeamId: liveGame.leftTeamId,
            leftGamesInRow: liveGame.leftTeamWinCount,
            rightTeamId: liveGame.rightTeamId,
            rightGamesInRow: liveGame.rightTeamWinCount,
            gameCount: liveGame.gameCount,
            lastLeftTeamId: liveGameRepository.getLastLeftTeamId(gameId: gameId)
        )
    }

    private func nextTeam4Only2GamesStep(_ rotation: Team4Rotation) -> Team4RotationStep? {
        let creationIndex = { (team: TeamUiModel) in self.teamCreationOrder.firstIndex(of: team.id) ?? Int.max }
        let restTeams = uiState.teamUiModelList
            .filter { $0.id != rotation.leftTeamId && $0.id != rotation.rightTeamId }
            .sorted { creationIndex($0) < creationIndex($1) }
        guard let firstRestTeam = restTeams.first else { return nil }

        let isFirstGame = rotation.gameCount == 0
        let isLeftTeamLeaving = !isFirstGame && rotation.leftGamesInRow >= 1
        
        let nextTeam: TeamUiModel
        if !isFirstGame, let lastLeftTeamId = rotation.lastLeftTeamId, restTeams.contains(where: { $0.id == lastLeftTeamId }) {
            nextTeam = restTeams.first { $0.id != lastLeftTeamId } ?? firstRestTeam
        } else {
            nextTeam = firstRestTeam
        }

        let nextRotation: Team4Rotation
        if isLeftTeamLeaving {
            nextRotation = Team4Rotation(
                leftTeamId: nextTeam.id,
                leftGamesInRow: 0,
                rightTeamId: rotation.rightTeamId,
                rightGamesInRow: rotation.rightGamesInRow + 1,
                gameCount: rotation.gameCount + 1,
                lastLeftTeamId: rotation.leftTeamId
            )
        } else {
            nextRotation = Team4Rotation(
                leftTeamId: rotation.leftTeamId,
                leftGamesInRow: rotation.leftGamesInRow + 1,
                rightTeamId: nextTeam.id,
                rightGamesInRow: 0,
                gameCount: rotation.gameCount + 1,
                lastLeftTeamId: rotation.rightTeamId
            )
        }
        return Team4RotationStep(isLeftTeamLeaving: isLeftTeamLeaving, nextTeam: nextTeam, rotation: nextRotation)
    }
    
    private func team4Only2GamesNextPlayingTeams(liveGame: LiveGameUiModel) -> [NextPlayingTeamsUiModel] {
        let teams = uiState.teamUiModelList
        var nextPlayingTeams: [NextPlayingTeamsUiModel] = []
        var rotation = team4Rotation(from: liveGame)
        for _ in 0..<2 {
            guard let step = nextTeam4Only2GamesStep(rotation) else { break }
            rotation = step.rotation
            nextPlayingTeams.append(
                NextPlayingTeamsUiModel(
                    leftTeam: teams.first { $0.id == rotation.leftTeamId },
                    rightTeam: teams.first { $0.id == rotation.rightTeamId }
                )
            )
        }
        return nextPlayingTeams
    }

    private func setTeam3Only2GamesNextPlayingTeams() {
        guard let liveGame = uiState.liveGameUiModel else { return }
        let teamList = uiState.teamUiModelList

        let currentLeftTeam = teamList.first { $0.id == liveGame.leftTeamId }
        let currentRightTeam = teamList.first { $0.id == liveGame.rightTeamId }
        let restTeam = teamList.first { $0.id != liveGame.leftTeamId && $0.id != liveGame.rightTeamId }

        let firstNextPlayingTeams: NextPlayingTeamsUiModel
        let secondNextPlayingTeams: NextPlayingTeamsUiModel

        if liveGame.leftTeamWinCount > liveGame.rightTeamWinCount {
            firstNextPlayingTeams = NextPlayingTeamsUiModel(leftTeam: restTeam, rightTeam: currentRightTeam)
            secondNextPlayingTeams = NextPlayingTeamsUiModel(leftTeam: restTeam, rightTeam: currentLeftTeam)
        } else {
            firstNextPlayingTeams = NextPlayingTeamsUiModel(leftTeam: currentLeftTeam, rightTeam: restTeam)
            secondNextPlayingTeams = NextPlayingTeamsUiModel(leftTeam: currentRightTeam, rightTeam: restTeam)
        }

        uiState.nextPlayingTeamsUiModelList = [firstNextPlayingTeams, secondNextPlayingTeams]
    }

    private func updateTeamsBlock() async throws {
        let teams = try teamRepository.getTeams(gameId: gameId)
        teamCreationOrder = teams.map(\.id)
        uiState.teamUiModelList = teams
            .sorted { lhs, rhs in
                if lhs.points != rhs.points { return lhs.points > rhs.points }
                if lhs.goalsDifference != rhs.goalsDifference { return lhs.goalsDifference > rhs.goalsDifference }
                return lhs.name < rhs.name
            }
    }

    private func updatePlayersBlock() async throws {
        var players: [PlayerUiModel] = []
        for team in uiState.teamUiModelList {
            players.append(contentsOf: try playerRepository.getPlayers(teamId: team.id))
        }
        uiState.playerUiModelList = players.sorted { lhs, rhs in
            if lhs.goals != rhs.goals { return lhs.goals > rhs.goals }
            if lhs.assists != rhs.assists { return lhs.assists > rhs.assists }
            if lhs.saves != rhs.saves { return lhs.saves > rhs.saves }
            let lhsOther = lhs.tackles + lhs.dribbles + lhs.shots + lhs.passes
            let rhsOther = rhs.tackles + rhs.dribbles + rhs.shots + rhs.passes
            if lhsOther != rhsOther { return lhsOther > rhsOther }
            if lhs.redCards != rhs.redCards { return lhs.redCards < rhs.redCards }
            if lhs.yellowCards != rhs.yellowCards { return lhs.yellowCards < rhs.yellowCards }
            if lhs.teamPoints != rhs.teamPoints { return lhs.teamPoints > rhs.teamPoints }
            if lhs.teamGoalsDifference != rhs.teamGoalsDifference { return lhs.teamGoalsDifference > rhs.teamGoalsDifference }
            if lhs.teamName != rhs.teamName { return lhs.teamName < rhs.teamName }
            let lhsNumber = lhs.number ?? Int.min
            let rhsNumber = rhs.number ?? Int.min
            if lhsNumber != rhsNumber { return lhsNumber < rhsNumber }
            return lhs.name < rhs.name
        }
    }

    private func onTimerClicked() {
        guard isLive else { return }
        if timer != nil {
            stopTimer()
        } else {
            startTimer()
        }
    }

    private func startTimer() {
        uiState.isTimerPlay = true
        resumeTimer()
    }

    private func resumeTimer() {
        guard timer == nil else { return }
        scheduleTimerMilestoneSound()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.timerMillis -= 1000
                if self.timerMillis <= 0 {
                    self.timerMillis = 0
                }
                self.timerValue = self.formatTime(self.timerMillis)

                if self.timerMillis == 60000 {
                    if !self.uiState.uiLimited && SoundSettingsStorage.isEnabled(.oneMinuteLeft) {
                        self.audioManager.playSound(self.minutaSoundName)
                    }
                } else if self.timerMillis == 10000 {
                    if !self.uiState.uiLimited && SoundSettingsStorage.isEnabled(.tenSecondsLeft) {
                        self.audioManager.playSound(self.doAutaSoundName)
                    }
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        uiState.isTimerPlay = false
        timer?.invalidate()
        timer = nil
        cancelTimerMilestoneSounds()
    }

    private func resetTimer() {
        stopTimer()
        timerMillis = timeInMinutes * 60 * 1000
        timerValue = formatTime(timerMillis)
        liveGameRepository.clearTimerValue(gameId: gameId)
    }
    
    private func scheduleTimerMilestoneSound() {
        if !uiState.uiLimited {
            let minutaDelay = Double(max(0, timerMillis - 60000)) / 1000.0
            let doAutaDelay = Double(max(0, timerMillis - 10000)) / 1000.0
            if SoundSettingsStorage.isEnabled(.oneMinuteLeft) {
                audioManager.scheduleTimerMilestoneSound(
                    soundName: "\(minutaSoundName)_caf",
                    afterSeconds: minutaDelay,
                    identifier: "timer_minuta",
                    title: NSLocalizedString("notification_title_minuta", comment: "")
                )
            }
            if SoundSettingsStorage.isEnabled(.tenSecondsLeft) {
                audioManager.scheduleTimerMilestoneSound(
                    soundName: "\(doAutaSoundName)_caf",
                    afterSeconds: doAutaDelay,
                    identifier: "timer_do_auta",
                    title: NSLocalizedString("notification_title_do_auta", comment: "")
                )
            }
        }
    }
    
    private func cancelTimerMilestoneSounds() {
        if !uiState.uiLimited {
            audioManager.cancelTimerMilestoneSounds()
        }
    }

    private func onLeftTeamClicked() {
        if isLive {
            uiState.showLeftTeamOptionsDropdown = true
        } else if uiState.teamUiModelList.count > 2 {
            uiState.showLeftTeamChangeDropdown = true
        }
    }

    private func onRightTeamClicked() {
        if isLive {
            uiState.showRightTeamOptionsDropdown = true
        } else if uiState.teamUiModelList.count > 2 {
            uiState.showRightTeamChangeDropdown = true
        }
    }

    private func onLeftTeamOptionSelected(_ option: TeamOption?) {
        uiState.showLeftTeamOptionsDropdown = false
        guard let option = option, let liveGame = uiState.liveGameUiModel else { return }

        let players = uiState.playerUiModelList
            .filter { $0.teamId == liveGame.leftTeamId }
            .sorted { lhs, rhs in
                if (lhs.number == nil) != (rhs.number == nil) {
                    return lhs.number != nil
                }
                if let lhsNumber = lhs.number, let rhsNumber = rhs.number, lhsNumber != rhsNumber {
                    return lhsNumber < rhsNumber
                }
                return lhs.name < rhs.name
            }

        let optionPlayers = OptionPlayersUiModel(
            option: option,
            teamId: liveGame.leftTeamId,
            playerUiModelList: players
        )
        effect = .showOptionPlayersBottomSheet(optionPlayersUiModel: optionPlayers)
    }

    private func onRightTeamOptionSelected(_ option: TeamOption?) {
        uiState.showRightTeamOptionsDropdown = false
        guard let option = option, let liveGame = uiState.liveGameUiModel else { return }

        let players = uiState.playerUiModelList
            .filter { $0.teamId == liveGame.rightTeamId }
            .sorted { lhs, rhs in
                if (lhs.number == nil) != (rhs.number == nil) {
                    return lhs.number != nil
                }
                if let lhsNumber = lhs.number, let rhsNumber = rhs.number, lhsNumber != rhsNumber {
                    return lhsNumber < rhsNumber
                }
                return lhs.name < rhs.name
            }

        let optionPlayers = OptionPlayersUiModel(
            option: option,
            teamId: liveGame.rightTeamId,
            playerUiModelList: players
        )
        effect = .showOptionPlayersBottomSheet(optionPlayersUiModel: optionPlayers)
    }

    private func onLeftTeamChangeClicked(_ teamId: UUID?) {
        uiState.showLeftTeamChangeDropdown = false
        guard let teamId = teamId,
              let liveGame = uiState.liveGameUiModel,
              let nextTeam = uiState.teamUiModelList.first(where: { $0.id == teamId }) else { return }

        Task {
            do {
                let updated = LiveGameUiModel(
                    id: liveGame.id,
                    gameId: liveGame.gameId,
                    leftTeamId: nextTeam.id,
                    leftTeamName: nextTeam.name,
                    leftTeamColor: nextTeam.color,
                    leftTeamGoals: 0,
                    leftTeamWinCount: 0,
                    rightTeamId: liveGame.rightTeamId,
                    rightTeamName: liveGame.rightTeamName,
                    rightTeamColor: liveGame.rightTeamColor,
                    rightTeamGoals: liveGame.rightTeamGoals,
                    rightTeamWinCount: liveGame.rightTeamWinCount,
                    gameCount: liveGame.gameCount,
                    isLive: liveGame.isLive
                )
                try liveGameRepository.updateLiveGame(updated)
                uiState.liveGameUiModel = updated
                restartTeam4RoundRobinCycle(liveGame: updated)
                setNextPlayingTeamsUiModelList()
            } catch {
                snackbarMessage = "Error changing team"
            }
        }
    }

    private func onRightTeamChangeClicked(_ teamId: UUID?) {
        uiState.showRightTeamChangeDropdown = false
        guard let teamId = teamId,
              let liveGame = uiState.liveGameUiModel,
              let nextTeam = uiState.teamUiModelList.first(where: { $0.id == teamId }) else { return }

        Task {
            do {
                let updated = LiveGameUiModel(
                    id: liveGame.id,
                    gameId: liveGame.gameId,
                    leftTeamId: liveGame.leftTeamId,
                    leftTeamName: liveGame.leftTeamName,
                    leftTeamColor: liveGame.leftTeamColor,
                    leftTeamGoals: liveGame.leftTeamGoals,
                    leftTeamWinCount: liveGame.leftTeamWinCount,
                    rightTeamId: nextTeam.id,
                    rightTeamName: nextTeam.name,
                    rightTeamColor: nextTeam.color,
                    rightTeamGoals: 0,
                    rightTeamWinCount: 0,
                    gameCount: liveGame.gameCount,
                    isLive: liveGame.isLive
                )
                try liveGameRepository.updateLiveGame(updated)
                uiState.liveGameUiModel = updated
                restartTeam4RoundRobinCycle(liveGame: updated)
                setNextPlayingTeamsUiModelList()
            } catch {
                snackbarMessage = "Error changing team"
            }
        }
    }

    private func onTeamChangeIconClicked() {
        guard let liveGame = uiState.liveGameUiModel else { return }

        Task {
            do {
                let swapped = LiveGameUiModel(
                    id: liveGame.id,
                    gameId: liveGame.gameId,
                    leftTeamId: liveGame.rightTeamId,
                    leftTeamName: liveGame.rightTeamName,
                    leftTeamColor: liveGame.rightTeamColor,
                    leftTeamGoals: liveGame.rightTeamGoals,
                    leftTeamWinCount: liveGame.rightTeamWinCount,
                    rightTeamId: liveGame.leftTeamId,
                    rightTeamName: liveGame.leftTeamName,
                    rightTeamColor: liveGame.leftTeamColor,
                    rightTeamGoals: liveGame.leftTeamGoals,
                    rightTeamWinCount: liveGame.leftTeamWinCount,
                    gameCount: liveGame.gameCount,
                    isLive: liveGame.isLive
                )
                try liveGameRepository.updateLiveGame(swapped)
                uiState.liveGameUiModel = swapped
                restartTeam4RoundRobinCycle(liveGame: swapped)
                setNextPlayingTeamsUiModelList()
            } catch {
                snackbarMessage = "Error swapping teams"
            }
        }
    }

    private func onOptionPlayersSelected(teamId: UUID, playerUiModel: PlayerUiModel, option: TeamOption) {
        trackGameEvent(AnalyticsEvent.gameActionRecorded, [AnalyticsParam.type: analyticsValue(option)])
        Task {
            do {
                var updatedPlayer = playerUiModel

                switch option {
                case .goal:
                    if let liveGame = uiState.liveGameUiModel {
                        var updated = liveGame
                        if teamId == liveGame.leftTeamId {
                            updated = liveGame.updating(leftTeamGoals: liveGame.leftTeamGoals + 1)
                        } else if teamId == liveGame.rightTeamId {
                            updated = liveGame.updating(rightTeamGoals: liveGame.rightTeamGoals + 1)
                        }
                        try liveGameRepository.updateLiveGame(updated)
                        uiState.liveGameUiModel = updated
                    }
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals + 1,
                        assists: playerUiModel.assists, dribbles: playerUiModel.dribbles,
                        passes: playerUiModel.passes, shots: playerUiModel.shots, saves: playerUiModel.saves,
                        tackles: playerUiModel.tackles,
                        yellowCards: playerUiModel.yellowCards, redCards: playerUiModel.redCards,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_goal", comment: ""), playerUiModel.name),
                            completion: {
                                self.playGoalSound()
                            }
                        )
                    }

                case .assist:
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals,
                        assists: playerUiModel.assists + 1, dribbles: playerUiModel.dribbles,
                        passes: playerUiModel.passes, shots: playerUiModel.shots, saves: playerUiModel.saves,
                        tackles: playerUiModel.tackles,
                        yellowCards: playerUiModel.yellowCards, redCards: playerUiModel.redCards,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_assist", comment: ""), playerUiModel.name),
                            completion: { self.audioManager.playSound(self.assistSoundName) }
                        )
                    }

                case .save:
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals,
                        assists: playerUiModel.assists, dribbles: playerUiModel.dribbles,
                        passes: playerUiModel.passes, shots: playerUiModel.shots, saves: playerUiModel.saves + 1,
                        tackles: playerUiModel.tackles,
                        yellowCards: playerUiModel.yellowCards, redCards: playerUiModel.redCards,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_save", comment: ""), playerUiModel.name),
                            completion: { self.audioManager.playSound(self.saveSoundName) }
                        )
                    }
                    
                case .tackle:
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals,
                        assists: playerUiModel.assists, dribbles: playerUiModel.dribbles,
                        passes: playerUiModel.passes, shots: playerUiModel.shots, saves: playerUiModel.saves,
                        tackles: playerUiModel.tackles + 1,
                        yellowCards: playerUiModel.yellowCards, redCards: playerUiModel.redCards,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_tackle", comment: ""), playerUiModel.name),
                            completion: { self.audioManager.playSound(GameSounds.stadiumApplause.fileName) }
                        )
                    }

                case .dribble:
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals,
                        assists: playerUiModel.assists, dribbles: playerUiModel.dribbles + 1,
                        passes: playerUiModel.passes, shots: playerUiModel.shots, saves: playerUiModel.saves,
                        tackles: playerUiModel.tackles,
                        yellowCards: playerUiModel.yellowCards, redCards: playerUiModel.redCards,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_dribble", comment: ""), playerUiModel.name),
                            completion: { self.audioManager.playSound(self.dribbleSoundName) }
                        )
                    }

                case .shot:
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals,
                        assists: playerUiModel.assists, dribbles: playerUiModel.dribbles,
                        passes: playerUiModel.passes, shots: playerUiModel.shots + 1, saves: playerUiModel.saves,
                        tackles: playerUiModel.tackles,
                        yellowCards: playerUiModel.yellowCards, redCards: playerUiModel.redCards,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_shot", comment: ""), playerUiModel.name),
                            completion: { self.audioManager.playSound(GameSounds.suiii.fileName) }
                        )
                    }
                    
                case .pass:
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals,
                        assists: playerUiModel.assists, dribbles: playerUiModel.dribbles,
                        passes: playerUiModel.passes + 1, shots: playerUiModel.shots, saves: playerUiModel.saves,
                        tackles: playerUiModel.tackles,
                        yellowCards: playerUiModel.yellowCards, redCards: playerUiModel.redCards,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_pass", comment: ""), playerUiModel.name),
                            completion: { self.audioManager.playSound(GameSounds.stadiumApplause.fileName) }
                        )
                    }

                case .yellowCard:
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals,
                        assists: playerUiModel.assists, dribbles: playerUiModel.dribbles,
                        passes: playerUiModel.passes, shots: playerUiModel.shots, saves: playerUiModel.saves,
                        tackles: playerUiModel.tackles,
                        yellowCards: playerUiModel.yellowCards + 1, redCards: playerUiModel.redCards,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_yellow_card", comment: ""), playerUiModel.name),
                            completion: { self.audioManager.playSound(GameSounds.penaltyRealMadrid.fileName) }
                        )
                    }

                case .redCard:
                    updatedPlayer = PlayerUiModel(
                        id: playerUiModel.id, teamId: playerUiModel.teamId,
                        teamColor: playerUiModel.teamColor, teamName: playerUiModel.teamName,
                        teamPoints: playerUiModel.teamPoints, teamGoalsDifference: playerUiModel.teamGoalsDifference,
                        name: playerUiModel.name,
                        goals: playerUiModel.goals,
                        assists: playerUiModel.assists, dribbles: playerUiModel.dribbles,
                        passes: playerUiModel.passes, shots: playerUiModel.shots, saves: playerUiModel.saves,
                        tackles: playerUiModel.tackles,
                        yellowCards: playerUiModel.yellowCards, redCards: playerUiModel.redCards + 1,
                        number: playerUiModel.number
                    )
                    if !uiState.uiLimited {
                        speakAction(
                            text: String(format: NSLocalizedString("text_to_speech_red_card", comment: ""), playerUiModel.name),
                            completion: { self.audioManager.playSound(GameSounds.penaltyRealMadrid.fileName) }
                        )
                    }
                }

                try playerRepository.updatePlayer(updatedPlayer)
                try playerHistoryRepository.updatePlayerHistory(playerId: updatedPlayer.id, option: option, value: 1)
                currentGameActions.append(PendingGameAction(
                    teamName: playerUiModel.teamName,
                    teamColor: playerUiModel.teamColor.rawValue,
                    playerName: playerUiModel.name,
                    playerNumber: playerUiModel.number,
                    actionType: option.rawValue,
                    elapsedSeconds: currentElapsedSeconds()
                ))
                try await updatePlayersBlock()
            } catch {
                snackbarMessage = "Error updating player"
            }
        }
    }

    private func onOptionPlayersAutoGoalSelected(teamId: UUID) {
        trackGameEvent(AnalyticsEvent.gameActionRecorded, [AnalyticsParam.type: "own_goal"])
        guard let liveGame = uiState.liveGameUiModel else { return }

        Task {
            do {
                var updated = liveGame
                if teamId == liveGame.leftTeamId {
                    updated = liveGame.updating(leftTeamGoals: liveGame.leftTeamGoals + 1)
                    
                    currentGameActions.append(PendingGameAction(
                        teamName: liveGame.leftTeamName,
                        teamColor: liveGame.leftTeamColor.rawValue,
                        playerName: NSLocalizedString("auto_goal", comment: ""),
                        playerNumber: nil,
                        actionType: TeamOption.goal.rawValue,
                        elapsedSeconds: currentElapsedSeconds()
                    ))
                } else if teamId == liveGame.rightTeamId {
                    updated = liveGame.updating(rightTeamGoals: liveGame.rightTeamGoals + 1)
                    
                    currentGameActions.append(PendingGameAction(
                        teamName: liveGame.rightTeamName,
                        teamColor: liveGame.rightTeamColor.rawValue,
                        playerName: NSLocalizedString("auto_goal", comment: ""),
                        playerNumber: nil,
                        actionType: TeamOption.goal.rawValue,
                        elapsedSeconds: currentElapsedSeconds()
                    ))
                }
                try liveGameRepository.updateLiveGame(updated)
                uiState.liveGameUiModel = updated
                
                
                
                if !uiState.uiLimited {
                    speakAction(
                        text: NSLocalizedString("team_option_players_auto_goal", comment: ""),
                        completion: {
                            self.playGoalSound()
                        }
                    )
                }
            } catch {
                snackbarMessage = "Error recording auto goal"
            }
        }
    }

    private func onStayTeamSelectionBottomSheetDismissed() {
        guard let liveGame = uiState.liveGameUiModel else { return }
        let ids = [liveGame.leftTeamId, liveGame.rightTeamId]

        Task {
            do {
                if let nextTeam = findNextTeam(excludingIds: ids) {
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                    try await updateLiveGameBlock()
                }
            } catch {
                snackbarMessage = "Error updating game"
            }
        }
    }

    private func onLeftTeamStayClicked() {
        guard let liveGame = uiState.liveGameUiModel else { return }
        let ids = [liveGame.leftTeamId, liveGame.rightTeamId]

        Task {
            do {
                if let nextTeam = findNextTeam(excludingIds: ids) {
                    try await updateLiveGameRightTeam(nextTeam: nextTeam, liveGame: liveGame)
                    try await updateLiveGameBlock()
                }
            } catch {
                snackbarMessage = "Error updating game"
            }
        }
    }

    private func onRightTeamStayClicked() {
        guard let liveGame = uiState.liveGameUiModel else { return }
        let ids = [liveGame.leftTeamId, liveGame.rightTeamId]

        Task {
            do {
                if let nextTeam = findNextTeam(excludingIds: ids) {
                    try await updateLiveGameLeftTeam(nextTeam: nextTeam, liveGame: liveGame)
                    try await updateLiveGameBlock()
                }
            } catch {
                snackbarMessage = "Error updating game"
            }
        }
    }

    private func currentElapsedSeconds() -> Int {
        let totalSeconds = timeInMinutes * 60
        let remaining = timerMillis / 1000
        return max(0, totalSeconds - remaining)
    }

    private func saveGameHistory(_ liveGame: LiveGameUiModel) {
        let winnerTeamName: String
        if liveGame.isLeftTeamWin {
            winnerTeamName = liveGame.leftTeamName
        } else if liveGame.isRightTeamWin {
            winnerTeamName = liveGame.rightTeamName
        } else {
            winnerTeamName = ""
        }
        let entry = GameHistoryEntryModel(
            gameId: gameId,
            gameNumber: liveGame.gameCount + 1,
            leftTeamName: liveGame.leftTeamName,
            leftTeamColor: liveGame.leftTeamColor.rawValue,
            leftTeamGoals: liveGame.leftTeamGoals,
            rightTeamName: liveGame.rightTeamName,
            rightTeamColor: liveGame.rightTeamColor.rawValue,
            rightTeamGoals: liveGame.rightTeamGoals,
            winnerTeamName: winnerTeamName,
            durationSeconds: pendingGameDurationSeconds
        )
        let entryId = gameHistoryRepository.saveEntry(entry)
        for action in currentGameActions {
            let event = GameHistoryActionEventModel(
                historyEntryId: entryId,
                teamName: action.teamName,
                teamColor: action.teamColor,
                playerName: action.playerName,
                playerNumber: action.playerNumber,
                actionType: action.actionType,
                elapsedSeconds: action.elapsedSeconds
            )
            gameHistoryRepository.saveActionEvent(event)
        }
        currentGameActions.removeAll()
    }

    private func onHistoryClicked() {
        Task {
            do {
                let history = try gameHistoryRepository.getGameHistory(gameId: gameId)
                effect = .showGameHistorySheet(history: history.reversed())
            } catch {
                snackbarMessage = "Error loading history"
            }
        }
    }

    /// Voice-over for a player action followed by its sound ([completion]).
    /// Each part can be switched off on the sound settings screen.
    private func speakAction(text: String, completion: @escaping () -> Void) {
        let playActionSound = {
            if SoundSettingsStorage.isEnabled(.actionSounds) {
                completion()
            }
        }
        guard SoundSettingsStorage.isEnabled(.actionVoice) else {
            playActionSound()
            return
        }
        audioManager.speak(text: text, completion: playActionSound)
    }

    private func onFunctionClicked(_ function: GameFunction) {
        trackGameEvent(AnalyticsEvent.functionOpened, [
            AnalyticsParam.function: analyticsValue(function),
            AnalyticsParam.locked: uiState.uiLimited,
            AnalyticsParam.source: AnalyticsSource.game,
        ])
        switch function {
        case .bestPlayers:
            onBestPlayersClicked()
        case .champions:
            onChampionsClicked()
        case .history:
            onHistoryClicked()
        case .edit:
            onEditGameClicked()
        case .clearResults:
            onClearResultsClicked()
        case .info:
            effect = .showGameInfoBottomSheet
        case .allResults:
            onAllResultsClicked()
        case .settings:
            effect = .openSoundSettingsScreen
        case .delete:
            onDeleteGameClicked()
        }
    }

    private func onBestPlayersClicked() {
        var bestPlayers: [BestPlayerUiModel] = []
        let players = uiState.playerUiModelList

        if let best = players.max(by: { lhs, rhs in
            let lhsScore = (lhs.goals * 3) + (lhs.assists * 2) + (lhs.saves * 2) + lhs.tackles + lhs.dribbles + lhs.passes + lhs.shots - lhs.yellowCards - (lhs.redCards * 3)
            let rhsScore = (rhs.goals * 3) + (rhs.assists * 2) + (rhs.saves * 2) + rhs.tackles + rhs.dribbles + rhs.passes + rhs.shots - rhs.yellowCards - (rhs.redCards * 3)
            return lhsScore < rhsScore
        }) {
            bestPlayers.append(BestPlayerUiModel(option: .bestPlayer, playerUiModel: best))
        }

        let statOptions: [(BestPlayerOption, (PlayerUiModel) -> Bool, (PlayerUiModel) -> Int)] = [
            (.goals, { $0.goals > 0 }, { $0.goals }),
            (.assists, { $0.assists > 0 }, { $0.assists }),
            (.saves, { $0.saves > 0 }, { $0.saves }),
            (.tackles, { $0.tackles > 0 }, { $0.tackles }),
            (.dribbles, { $0.dribbles > 0 }, { $0.dribbles }),
            (.passes, { $0.passes > 0 }, { $0.passes }),
            (.shots, { $0.shots > 0 }, { $0.shots }),
        ]

        for (option, filter, selector) in statOptions {
            if let best = players.filter(filter).max(by: { selector($0) < selector($1) }) {
                bestPlayers.append(BestPlayerUiModel(option: option, playerUiModel: best))
            }
        }

        if let aggressive = players.filter({ $0.yellowCards > 0 || $0.redCards > 0 })
            .reversed()
            .max(by: { ($0.yellowCards + ($0.redCards * 3)) < ($1.yellowCards + ($1.redCards * 3)) }) {
            bestPlayers.append(BestPlayerUiModel(option: .aggressivePlayer, playerUiModel: aggressive))
        }

        effect = .showBestPlayersBottomSheet(bestPlayers: bestPlayers)
    }

    private func onChampionsClicked() {
        if uiState.gameUiModel?.teamQuantity == .team2 {
            onTeam2ChampionsClicked()
            return
        }
        guard let championTeam = uiState.teamUiModelList.first, championTeam.games > 0 else {
            snackbarMessage = NSLocalizedString("champions_empty", comment: "")
            return
        }
        let players = uiState.playerUiModelList.filter { $0.teamId == championTeam.id }
        effect = .showChampionsBottomSheet(champions: ChampionsUiModel.make(team: championTeam, players: players))
    }

    private func onTeam2ChampionsClicked() {
        guard let liveGame = uiState.liveGameUiModel else { return }
        guard liveGame.leftTeamGoals != liveGame.rightTeamGoals else {
            snackbarMessage = NSLocalizedString("champions_draw", comment: "")
            return
        }
        let isLeftLeading = liveGame.leftTeamGoals > liveGame.rightTeamGoals
        let championTeamId = isLeftLeading ? liveGame.leftTeamId : liveGame.rightTeamId
        guard let championTeam = uiState.teamUiModelList.first(where: { $0.id == championTeamId }) else { return }
        let score = isLeftLeading
            ? ChampionsScore(goals: liveGame.leftTeamGoals, conceded: liveGame.rightTeamGoals)
            : ChampionsScore(goals: liveGame.rightTeamGoals, conceded: liveGame.leftTeamGoals)
        let players = uiState.playerUiModelList.filter { $0.teamId == championTeam.id }
        effect = .showChampionsBottomSheet(champions: ChampionsUiModel.make(team: championTeam, players: players, score: score))
    }

    private func onEditGameClicked() {
        if isLive {
            snackbarMessage = NSLocalizedString("update_game_snackbar_text", comment: "")
        } else {
            effect = .openUpdateGame(gameId: gameId)
        }
    }

    private func onClearResultsClicked() {
        if isLive {
            snackbarMessage = NSLocalizedString("finish_game_snackbar_text", comment: "")
        } else {
            effect = .showClearResultsConfirmationBottomSheet
        }
    }

    private func onAllResultsClicked() {
        if isLive {
            snackbarMessage = NSLocalizedString("open_game_results_snackbar_text", comment: "")
        } else {
            effect = .openGameResultsScreen(gameId: gameId)
        }
    }

    private func onDeleteGameClicked() {
        if isLive {
            snackbarMessage = NSLocalizedString("delete_game_snackbar_text", comment: "")
        } else {
            effect = .showDeleteGameConfirmationBottomSheet
        }
    }

    private func onSavePlayerResultClicked(playerResultUiModel: PlayerResultUiModel, value: Int) {
        Task {
            do {
                var player = playerResultUiModel.playerUiModel
                
                var diffs = 0
                
                switch playerResultUiModel.option {
                case .goal:
                    diffs = value - player.goals
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: value, assists: player.assists, dribbles: player.dribbles,
                        passes: player.passes, shots: player.shots, saves: player.saves,
                        tackles: player.tackles,
                        yellowCards: player.yellowCards, redCards: player.redCards,
                        number: player.number
                    )
                case .assist:
                    diffs = value - player.assists
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: player.goals, assists: value, dribbles: player.dribbles,
                        passes: player.passes, shots: player.shots, saves: player.saves,
                        tackles: player.tackles,
                        yellowCards: player.yellowCards, redCards: player.redCards,
                        number: player.number
                    )
                case .save:
                    diffs = value - player.saves
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: player.goals, assists: player.assists, dribbles: player.dribbles,
                        passes: player.passes, shots: player.shots, saves: value,
                        tackles: player.tackles,
                        yellowCards: player.yellowCards, redCards: player.redCards,
                        number: player.number
                    )
                case .tackle:
                    diffs = value - player.tackles
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: player.goals, assists: player.assists, dribbles: player.dribbles,
                        passes: player.passes, shots: player.shots, saves: player.saves,
                        tackles: value,
                        yellowCards: player.yellowCards, redCards: player.redCards,
                        number: player.number
                    )
                case .dribble:
                    diffs = value - player.dribbles
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: player.goals, assists: player.assists, dribbles: value,
                        passes: player.passes, shots: player.shots, saves: player.saves,
                        tackles: player.tackles,
                        yellowCards: player.yellowCards, redCards: player.redCards,
                        number: player.number
                    )
                case .shot:
                    diffs = value - player.shots
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: player.goals, assists: player.assists, dribbles: player.dribbles,
                        passes: player.passes, shots: value, saves: player.saves,
                        tackles: player.tackles,
                        yellowCards: player.yellowCards, redCards: player.redCards,
                        number: player.number
                    )
                case .pass:
                    diffs = value - player.passes
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: player.goals, assists: player.assists, dribbles: player.dribbles,
                        passes: value, shots: player.shots, saves: player.saves,
                        tackles: player.tackles,
                        yellowCards: player.yellowCards, redCards: player.redCards,
                        number: player.number
                    )
                case .yellowCard:
                    diffs = value - player.yellowCards
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: player.goals, assists: player.assists, dribbles: player.dribbles,
                        passes: player.passes, shots: player.shots, saves: player.saves,
                        tackles: player.tackles,
                        yellowCards: value, redCards: player.redCards,
                        number: player.number
                    )
                case .redCard:
                    diffs = value - player.redCards
                    player = PlayerUiModel(
                        id: player.id, teamId: player.teamId, teamColor: player.teamColor,
                        teamName: player.teamName, teamPoints: player.teamPoints,
                        teamGoalsDifference: player.teamGoalsDifference, name: player.name,
                        goals: player.goals, assists: player.assists, dribbles: player.dribbles,
                        passes: player.passes, shots: player.shots, saves: player.saves,
                        tackles: player.tackles,
                        yellowCards: player.yellowCards, redCards: value,
                        number: player.number
                    )
                }

                if diffs > 0 {
                    for _ in 0..<diffs {
                        currentGameActions.append(PendingGameAction(
                            teamName: player.teamName,
                            teamColor: player.teamColor.rawValue,
                            playerName: player.name,
                            playerNumber: player.number,
                            actionType: playerResultUiModel.option.rawValue,
                            elapsedSeconds: currentElapsedSeconds()
                        ))
                    }
                } else if diffs < 0 {
                    var remainingToRemove = -diffs
                    for index in currentGameActions.indices.reversed() {
                        guard remainingToRemove > 0 else { break }
                        let action = currentGameActions[index]
                        if action.actionType == playerResultUiModel.option.rawValue,
                           action.teamName == player.teamName,
                           action.playerName == player.name {
                            currentGameActions.remove(at: index)
                            remainingToRemove -= 1
                        }
                    }
                }

                try playerRepository.updatePlayer(player)
                try playerHistoryRepository.updatePlayerHistory(playerId: player.id, option: playerResultUiModel.option, value: diffs)
                try await updatePlayersBlock()
                snackbarMessage = NSLocalizedString("save_success", comment: "")
            } catch {
                snackbarMessage = "Error saving player result"
            }
        }
    }

    private func onSaveTeamResultClicked(teamResultUiModel: TeamResultUiModel, value: Int) {
        Task {
            do {
                let option = teamResultUiModel.option
                let diff = value - teamResultUiModel.value
                let updated = teamResultUiModel.teamUiModel.withValue(value, for: option)
                try teamRepository.updateTeam(updated)
                if let model = try teamHistoryRepository.getTeamHistoryEntity(teamId: updated.id) {
                    model.setValue(max(model.value(of: option) + diff, 0), for: option)
                }
                try await updateTeamsBlock()
                snackbarMessage = NSLocalizedString("save_success", comment: "")
            } catch {
                snackbarMessage = "Error saving team result"
            }
        }
    }

    private func onSaveLiveGameResultClicked(liveGameResultUiModel: LiveGameResultUiModel, value: Int) {
        guard var liveGame = uiState.liveGameUiModel else { return }

        if liveGameResultUiModel.isLeftTeam {
            liveGame = liveGame.updating(leftTeamGoals: value)
        } else {
            liveGame = liveGame.updating(rightTeamGoals: value)
        }
        uiState.liveGameUiModel = liveGame

        Task {
            do {
                try liveGameRepository.updateLiveGame(liveGame)
                snackbarMessage = NSLocalizedString("save_success", comment: "")
            } catch {
                snackbarMessage = "Error saving result"
            }
        }
    }

    func saveTimerOnExit() {
        if isLive && !isGameDeleted {
            liveGameRepository.saveTimerValue(gameId: gameId, value: timerMillis)
        }
        stopTimer()
        backgroundDate = nil
    }

    func createAddGameViewModel(gameId: UUID) -> AddGameViewModel {
        AddGameViewModel(
            gameId: gameId,
            gameRepository: gameRepository,
            liveGameRepository: liveGameRepository,
            teamRepository: teamRepository,
            teamHistoryRepository: teamHistoryRepository,
            playerRepository: playerRepository,
            playerHistoryRepository: playerHistoryRepository
        )
    }

    func refreshData() {
        fetchGame()
    }

    func createGameResultsViewModel(gameId: UUID, modelContext: ModelContext) -> GameResultsViewModel {
        GameResultsViewModel(
            gameId: gameId,
            modelContext: modelContext
        )
    }
    
    private func trackGameEvent(_ event: String, _ params: [String: Any?] = [:]) {
        var all = gameContextParams()
        params.forEach { all[$0.key] = $0.value }
        Analytics.shared.track(event, all)
    }

    private func gameContextParams() -> [String: Any?] {
        guard let game = uiState.gameUiModel else { return [:] }
        return [
            AnalyticsParam.teamQuantity: game.teamQuantity.rawValue,
            AnalyticsParam.gameFormat: game.gameFormat.rawValue,
            AnalyticsParam.rule: analyticsValue(game.gameRule),
            AnalyticsParam.matchMinutes: game.timeInMinutes,
            AnalyticsParam.pitchSurface: analyticsValue(game.pitchSurface),
        ]
    }
}
