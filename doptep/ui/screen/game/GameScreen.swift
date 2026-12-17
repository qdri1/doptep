//
//  GameScreen.swift
//  doptep
//

import SwiftUI
import RevenueCat

struct GameScreen: View {
    private enum TeamActionSide { case left, right }
    private enum TeamActionPage {
        case options
        case players(OptionPlayersUiModel)
    }

    @StateObject private var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    init(viewModel: GameViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    @State private var showTeamActionSheet = false
    @State private var teamActionSide: TeamActionSide = .left
    @State private var teamActionPage: TeamActionPage = .options
    @State private var showPlayerResultSheet = false
    @State private var showLiveGameResultSheet = false
    @State private var showStayTeamSheet = false
    @State private var showDeleteConfirmation = false
    @State private var showClearResultsConfirmation = false
    @State private var showFinishGameConfirmation = false
    @State private var showGoBackConfirmation = false
    @State private var showGameInfoSheet = false
    @State private var showBestPlayersSheet = false
    @State private var showAddGameScreen = false
    @State private var updateGameId: UUID?
    @State private var showGameResultsScreen = false
    @State private var showSoundSettingsScreen = false
    @State private var showActivationScreen = false
    /// Where the activation screen was opened from (paywall_viewed source) and whether the free limit was used up then.
    @State private var activationSource = AnalyticsSource.game
    @State private var activationFromLimit = false
    @State private var gameResultsGameId: UUID?
    @State private var showLeftTeamChangeDropdown = false
    @State private var showRightTeamChangeDropdown = false

    @State private var currentPlayerResult: PlayerResultUiModel?
    @State private var showTeamResultSheet = false
    @State private var currentTeamResult: TeamResultUiModel?
    @State private var currentLiveGameResult: LiveGameResultUiModel?
    @State private var currentBestPlayers: [BestPlayerUiModel] = []
    @State private var showChampionsSheet = false
    @State private var currentChampions: ChampionsUiModel?
    @State private var showGameHistorySheet = false
    @State private var currentGameHistory: [GameHistoryEntryUiModel] = []
    @State private var showCustomizeColumnsSheet = false
    @State private var hiddenStatOptions: Set<TeamOption> = []

    var body: some View {
        withConfirmationDialogs(
            withAlerts(
                withNavigationDestinations(
                    withSheets(
                        withOnChangeHandlers(mainContent)
                    )
                )
            )
        )
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    if viewModel.uiState.billingType == .limited {
                        activationInfoBlock
                    }
                    infoSection
                    if viewModel.uiState.gameUiModel == nil {
                        scoreboardSkeleton
                    } else if let liveGame = viewModel.uiState.liveGameUiModel {
                        scoreboardSection(liveGame: liveGame)
                    }
                    timerSection
                    soundsSection
                    if viewModel.uiState.teamUiModelList.count > 2 {
                        teamsLeaderboard
                    }
                    playersLeaderboard
                    functionsSection
                    if viewModel.uiState.billingType.isPremium {
                        premiumInfoBlock
                    }
                }
                .padding(.vertical, 16)
                .containerRelativeFrame(.horizontal)
            }
        }
        .background(AppColor.background)
        .navigationBarHidden(true)
        .enableSwipeBack()
        .snackbar(message: $viewModel.snackbarMessage)
        .onAppear {
            hiddenStatOptions = HiddenColumnsStorage.load(gameId: viewModel.gameId)
        }
        .onDisappear {
            if !isChildScreenShown {
                viewModel.saveTimerOnExit()
            }
        }
    }

    private var isChildScreenShown: Bool {
        showAddGameScreen || showGameResultsScreen || showSoundSettingsScreen || showActivationScreen
    }

    // MARK: - onChange

    private func withOnChangeHandlers<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: viewModel.effect) { _, effect in
                handleEffect(effect)
            }
            .onChange(of: viewModel.uiState.showLeftTeamOptionsDropdown) { _, newValue in
                if newValue {
                    teamActionSide = .left
                    teamActionPage = .options
                    showTeamActionSheet = true
                }
            }
            .onChange(of: viewModel.uiState.showRightTeamOptionsDropdown) { _, newValue in
                if newValue {
                    teamActionSide = .right
                    teamActionPage = .options
                    showTeamActionSheet = true
                }
            }
            .onChange(of: viewModel.uiState.showLeftTeamChangeDropdown) { _, newValue in
                showLeftTeamChangeDropdown = newValue
            }
            .onChange(of: viewModel.uiState.showRightTeamChangeDropdown) { _, newValue in
                showRightTeamChangeDropdown = newValue
            }
            .onChange(of: hiddenStatOptions) { _, newValue in
                HiddenColumnsStorage.save(newValue, gameId: viewModel.gameId)
            }
            .onChange(of: showAddGameScreen) { _, newValue in
                if !newValue { viewModel.refreshData() }
            }
    }

    // MARK: - sheet

    private func withSheets<Content: View>(_ content: Content) -> some View {
        content
            .sheet(isPresented: $showTeamActionSheet, onDismiss: {
                if case .options = teamActionPage {
                    if teamActionSide == .left {
                        viewModel.send(.onLeftTeamOptionSelected(option: nil))
                    } else {
                        viewModel.send(.onRightTeamOptionSelected(option: nil))
                    }
                }
                teamActionPage = .options
            }) {
                teamActionSheetContent
            }
            .sheet(isPresented: $showBestPlayersSheet) {
                BestPlayersSheet(bestPlayers: currentBestPlayers)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showChampionsSheet) {
                if let currentChampions {
                    ChampionsSheet(champions: currentChampions)
                        .presentationDetents([.large])
                }
            }
            .sheet(isPresented: $showGameHistorySheet) {
                GameHistorySheet(gameHistory: currentGameHistory)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showCustomizeColumnsSheet) {
                CustomizeColumnsSheet(hiddenOptions: $hiddenStatOptions)
                    .presentationDetents([.medium])
            }
            .sheet(isPresented: $showGameInfoSheet) {
                GameInfoSheet()
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showPlayerResultSheet) {
                if let playerResult = currentPlayerResult {
                    PlayerResultSheet(
                        playerResult: playerResult,
                        onSave: { option, value in
                            let updatedResult = PlayerResultUiModel(
                                playerUiModel: playerResult.playerUiModel,
                                option: option
                            )
                            viewModel.send(.onSavePlayerResultClicked(
                                playerResultUiModel: updatedResult,
                                playerResultValue: value
                            ))
                            showPlayerResultSheet = false
                        },
                        onDismiss: { showPlayerResultSheet = false }
                    )
                    .presentationDetents([.medium])
                }
            }
            .sheet(isPresented: $showTeamResultSheet) {
                if let teamResult = currentTeamResult {
                    GameTeamResultSheet(
                        teamResultUiModel: teamResult,
                        onSaveClicked: { result, value in
                            viewModel.send(.onSaveTeamResultClicked(
                                teamResultUiModel: result,
                                teamResultValue: value
                            ))
                            showTeamResultSheet = false
                        },
                        onDismissed: { showTeamResultSheet = false }
                    )
                    .presentationDetents([.medium])
                }
            }
            .sheet(isPresented: $showLiveGameResultSheet) {
                if let liveGameResult = currentLiveGameResult {
                    LiveGameResultSheet(
                        liveGameResult: liveGameResult,
                        onSave: { value in
                            viewModel.send(.onSaveLiveGameResultClicked(
                                liveGameResultUiModel: liveGameResult,
                                teamGoalsValue: value
                            ))
                            showLiveGameResultSheet = false
                        },
                        onDismiss: { showLiveGameResultSheet = false }
                    )
                    .presentationDetents([.medium])
                }
            }
            .sheet(isPresented: $showLeftTeamChangeDropdown, onDismiss: {
                viewModel.send(.onLeftTeamChangeClicked(teamId: nil))
                showLeftTeamChangeDropdown = false
            }) {
                if let liveGame = viewModel.uiState.liveGameUiModel {
                    TeamChangeDropdown(
                        teams: viewModel.uiState.teamUiModelList,
                        excludeTeamIds: [liveGame.leftTeamId, liveGame.rightTeamId],
                        onTeamSelected: { teamId in
                            viewModel.send(.onLeftTeamChangeClicked(teamId: teamId))
                            showLeftTeamChangeDropdown = false
                        },
                        onDismiss: {
                            viewModel.send(.onLeftTeamChangeClicked(teamId: nil))
                            showLeftTeamChangeDropdown = false
                        }
                    )
                    .presentationDetents([.medium])
                }
            }
            .sheet(isPresented: $showRightTeamChangeDropdown, onDismiss: {
                viewModel.send(.onRightTeamChangeClicked(teamId: nil))
                showRightTeamChangeDropdown = false
            }) {
                if let liveGame = viewModel.uiState.liveGameUiModel {
                    TeamChangeDropdown(
                        teams: viewModel.uiState.teamUiModelList,
                        excludeTeamIds: [liveGame.leftTeamId, liveGame.rightTeamId],
                        onTeamSelected: { teamId in
                            viewModel.send(.onRightTeamChangeClicked(teamId: teamId))
                            showRightTeamChangeDropdown = false
                        },
                        onDismiss: {
                            viewModel.send(.onRightTeamChangeClicked(teamId: nil))
                            showRightTeamChangeDropdown = false
                        }
                    )
                    .presentationDetents([.medium])
                }
            }
            .sheet(isPresented: $showStayTeamSheet) {
                if let liveGame = viewModel.uiState.liveGameUiModel {
                    VStack(spacing: 0) {
                        Text(NSLocalizedString("choose_staying_team", comment: ""))
                            .font(.bodyMedium)
                            .foregroundColor(AppColor.onSurface)
                            .padding(.vertical, 20)

                        Divider()
                            .frame(height: 1)
                            .overlay(AppColor.background)

                        Button {
                            showStayTeamSheet = false
                            viewModel.send(.onLeftTeamStayClicked)
                        } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(liveGame.leftTeamColor.color)
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(liveGame.leftTeamColor.color == .white ? AppColor.surfaceVariant : Color.clear, lineWidth: 1)
                                    )
                                Text(liveGame.leftTeamName)
                                    .font(.bodySmall)
                                    .foregroundColor(AppColor.onSurface)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 16)
                        }

                        Divider()
                            .frame(height: 1)
                            .overlay(AppColor.background)

                        Button {
                            showStayTeamSheet = false
                            viewModel.send(.onRightTeamStayClicked)
                        } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(liveGame.rightTeamColor.color)
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(liveGame.rightTeamColor.color == .white ? AppColor.surfaceVariant : Color.clear, lineWidth: 1)
                                    )
                                Text(liveGame.rightTeamName)
                                    .font(.bodySmall)
                                    .foregroundColor(AppColor.onSurface)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 16)
                        }
                    }
                    .background(AppColor.surface)
                    .interactiveDismissDisabled(true)
                    .presentationDetents([.height(180)])
                }
            }
    }

    // MARK: - navigationDestination

    private func withNavigationDestinations<Content: View>(_ content: Content) -> some View {
        content
            .navigationDestination(isPresented: $showAddGameScreen) {
                if let gameId = updateGameId {
                    AddGameScreen(viewModel: viewModel.createAddGameViewModel(gameId: gameId))
                }
            }
            .navigationDestination(isPresented: $showGameResultsScreen) {
                if let gameId = gameResultsGameId {
                    GameResultsScreen(viewModel: viewModel.createGameResultsViewModel(gameId: gameId, modelContext: modelContext))
                }
            }
            .navigationDestination(isPresented: $showSoundSettingsScreen) {
                SoundSettingsScreen()
            }
            // One screen for the paywall and the "activated" state (as on Android): it switches by itself after a purchase.
            .navigationDestination(isPresented: $showActivationScreen) {
                ActivationScreen(source: activationSource, fromLimit: activationFromLimit)
            }
    }

    // MARK: - alert

    private func withAlerts<Content: View>(_ content: Content) -> some View {
        content
    }

    // MARK: - confirmationDialog

    private func withConfirmationDialogs<Content: View>(_ content: Content) -> some View {
        content
            .confirmationDialog("", isPresented: $showDeleteConfirmation) {
                Button(NSLocalizedString("delete", comment: ""), role: .destructive) {
                    viewModel.send(.onDeleteGameConfirmationClicked)
                }
            } message: {
                Text(NSLocalizedString("delete_game_confirmation", comment: ""))
                    .font(.bodySmall)
            }
            .confirmationDialog("", isPresented: $showClearResultsConfirmation) {
                Button(NSLocalizedString("clear", comment: ""), role: .destructive) {
                    viewModel.send(.onClearResultsConfirmationClicked)
                }
            } message: {
                Text(NSLocalizedString("clear_results_confirmation", comment: ""))
            }
            .confirmationDialog("", isPresented: $showFinishGameConfirmation) {
                Button(NSLocalizedString("finish", comment: ""), role: .destructive) {
                    viewModel.send(.onFinishGameConfirmationClicked)
                }
            } message: {
                Text(NSLocalizedString("finish_game_confirmation", comment: ""))
                    .font(.bodySmall)
            }
            .confirmationDialog("", isPresented: $showGoBackConfirmation) {
                Button(NSLocalizedString("leave", comment: ""), role: .destructive) {
                    viewModel.send(.onGoBackConfirmationClicked)
                }
            } message: {
                Text(NSLocalizedString("go_back_confirmation", comment: ""))
                    .font(.bodySmall)
            }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.send(.onBackClicked)
            } label: {
                Image(systemName: "arrow.left")
                    .font(.titleLarge)
                    .foregroundColor(AppColor.onSurface)
            }

            Text(viewModel.uiState.gameUiModel?.name ?? "")
                .font(.titleMedium)
                .foregroundColor(AppColor.onSurface)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding()
        .background(AppColor.surface)
    }

    /// Bottom mini block for premium users: badge + "you have the full version".
    /// Styled as a soft gold "status" card so it doesn't read as another function row.
    /// Tapping anywhere on it opens the Activated screen.
    private var premiumInfoBlock: some View {
        Button {
            viewModel.send(.onPremiumBadgeClicked)
        } label: {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(NSLocalizedString("activation_plan_activated_text", comment: ""))
                        .font(.bodyMedium)
                        .foregroundColor(PaywallColor.greenDark)
                        .multilineTextAlignment(.leading)
                    premiumBadge
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Visual "button": the whole card is the tap target.
                gradientCapsuleLabel(NSLocalizedString("premium_info_details", comment: ""))
            }
            .goldCardStyle()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private var premiumBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 14))
                .symbolRenderingMode(.palette)
                .foregroundStyle(PaywallColor.greenDark, PaywallColor.gold)
            Text("Premium")
                .font(.custom("Montserrat-SemiBold", size: 12))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            LinearGradient(
                colors: [PaywallColor.green, PaywallColor.greenDark],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(Capsule())
        .fixedSize()
    }

    /// Green gradient capsule used as a visual button inside the gold cards.
    private func gradientCapsuleLabel(_ title: String) -> some View {
        Text(title)
            .font(.labelMedium)
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                LinearGradient(
                    colors: [PaywallColor.green, PaywallColor.greenDark],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(Capsule())
            .fixedSize()
    }

    /// Shared pitch-card shell (gradient, grass stripes, rounded border,
    /// shadow) so the scoreboard, timer and start/finish sections all read
    /// as one visual family while staying separate, independently spaced
    /// blocks in the layout.
    private var pitchSurface: PitchSurface {
        viewModel.uiState.gameUiModel?.pitchSurface ?? .grass
    }

    private var pitchStyle: PitchStyle {
        pitchSurface.style
    }

    private func pitchCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 16) {
            content()
        }
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .background(ScoreboardBackground(surface: pitchSurface))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.18), Color.white.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: pitchStyle.deep.opacity(0.4), radius: 20, x: 0, y: 10)
        .padding(.horizontal, 16)
    }

    /// Placeholder shown while the initial game/live-game data is still
    /// loading, sized to match the real scoreboard card so it doesn't pop
    /// in and shove the rest of the screen down once data arrives.
    private var scoreboardSkeleton: some View {
        pitchCard {
            Capsule()
                .fill(Color.white.opacity(0.10))
                .frame(width: 70, height: 22)
                .shimmering()

            HStack(spacing: 4) {
                skeletonTeamColumn

                Circle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 52, height: 52)
                    .shimmering()

                skeletonTeamColumn
            }
        }
    }

    private var skeletonTeamColumn: some View {
        VStack(spacing: 10) {
            Circle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 38, height: 38)
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.10))
                .frame(width: 44, height: 40)
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.white.opacity(0.08))
                .frame(width: 70, height: 12)
        }
        .frame(maxWidth: .infinity)
        .shimmering()
    }

    private func scoreboardSection(liveGame: LiveGameUiModel) -> some View {
        pitchCard {
            matchStatusBadge(liveGame: liveGame)

            HStack(spacing: 4) {
                teamScoreView(
                    name: liveGame.leftTeamName,
                    color: liveGame.leftTeamColor.color,
                    goals: liveGame.leftTeamGoals,
                    winCount: liveGame.leftTeamWinCount,
                    isWinning: liveGame.isLeftTeamWin,
                    isLeft: true
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.send(.onLeftTeamClicked)
                }
                .onLongPressGesture {
                    if let liveGame = viewModel.uiState.liveGameUiModel {
                        viewModel.send(
                            .onLiveGameResultClicked(
                                liveGameResultUiModel: LiveGameResultUiModel(
                                    liveGameUiModel: liveGame,
                                    isLeftTeam: true
                                )
                            )
                        )
                    }
                }

                centerDivider(liveGame: liveGame)
                    .padding(.horizontal, 2)

                teamScoreView(
                    name: liveGame.rightTeamName,
                    color: liveGame.rightTeamColor.color,
                    goals: liveGame.rightTeamGoals,
                    winCount: liveGame.rightTeamWinCount,
                    isWinning: liveGame.isRightTeamWin,
                    isLeft: false
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.send(.onRightTeamClicked)
                }
                .onLongPressGesture {
                    if let liveGame = viewModel.uiState.liveGameUiModel {
                        viewModel.send(
                            .onLiveGameResultClicked(
                                liveGameResultUiModel: LiveGameResultUiModel(
                                    liveGameUiModel: liveGame,
                                    isLeftTeam: false
                                )
                            )
                        )
                    }
                }
            }
            .background(PitchCenterMark(alpha: pitchStyle.centerMarkAlpha))

            if shouldShowStreak {
                streakRow(liveGame: liveGame)
            }

            if !viewModel.uiState.nextPlayingTeamsUiModelList.isEmpty {
                nextPlayingFooter
            } else if !viewModel.uiState.restTeamUiModelList.isEmpty {
                restFooter
            } else if viewModel.uiState.gameUiModel?.teamQuantity.isManual == true
                        && !viewModel.uiState.lastPlayedGamesUiModelList.isEmpty {
                lastPlayedFooter
            }
        }
    }

    private var shouldShowStreak: Bool {
        guard let gameUiModel = viewModel.uiState.gameUiModel else { return false }
        if gameUiModel.teamQuantity == .team4, let rule = gameUiModel.gameRule as? GameRuleTeam4 {
            return rule != .only2Games && rule != .roundRobin
        }
        guard gameUiModel.teamQuantity == .team3, let rule = gameUiModel.gameRule as? GameRuleTeam3 else { return false }
        return rule == .winnerStay3 || rule == .winnerStay4 || rule == .winnerStayUnlimited
    }

    private func matchStatusBadge(liveGame: LiveGameUiModel) -> some View {
        Group {
            if liveGame.isLive {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: "#FF4B4B"))
                        .frame(width: 7, height: 7)
                        .phaseAnimator([false, true]) { view, phase in
                            view
                                .scaleEffect(phase ? 1.6 : 1.0)
                                .opacity(phase ? 0.4 : 1.0)
                        } animation: { _ in
                            .easeInOut(duration: 0.9)
                        }
                    Text("LIVE")
                        .font(.labelSmall)
                        .tracking(1.2)
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color(hex: "#FF4B4B").opacity(0.22)))
                .overlay(Capsule().stroke(Color(hex: "#FF4B4B").opacity(0.5), lineWidth: 1))
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "sportscourt.fill")
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "#FFD54A"))
                    Text(matchStatusText(liveGame: liveGame))
                        .font(.labelSmall)
                        .foregroundColor(.white.opacity(0.8))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
        }
    }

    private func matchStatusText(liveGame: LiveGameUiModel) -> String {
        if viewModel.uiState.gameUiModel?.teamQuantity == .team2 {
            return String(format: NSLocalizedString("half_count", comment: ""), "\(liveGame.gameCount)")
        } else {
            return String(format: NSLocalizedString("game_count", comment: ""), "\(liveGame.gameCount)")
        }
    }

    private func centerDivider(liveGame: LiveGameUiModel) -> some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.06))
                .frame(width: 52, height: 52)
            Circle()
                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                .frame(width: 52, height: 52)

            if liveGame.isLive {
                LottieView(name: "soccer-ball")
                    .frame(width: pitchStyle.ballSize, height: pitchStyle.ballSize)
            } else {
                Button {
                    viewModel.send(.onTeamChangeIconClicked)
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white.opacity(0.9))
                }
            }
        }
        .frame(width: 52, height: 52)
        .contentShape(Circle())
        .onTapGesture {
            if liveGame.isLive {
                viewModel.send(.onDopClicked)
            }
        }
    }

    private func streakRow(liveGame: LiveGameUiModel) -> some View {
        HStack(spacing: 8) {
            streakPill(count: liveGame.leftTeamWinCount)
                .frame(maxWidth: .infinity)
            streakPill(count: liveGame.rightTeamWinCount)
                .frame(maxWidth: .infinity)
        }
    }

    private func streakPill(count: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .font(.system(size: 10))
                .foregroundColor(Color(hex: "#FFB020"))
            Text(String(format: NSLocalizedString("win_streak", comment: ""), "\(count)"))
                .font(.labelSmall)
                .foregroundColor(.white.opacity(0.75))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    private func scoreboardDivider(title: String) -> some View {
        HStack(spacing: 12) {
            Rectangle().frame(maxWidth: .infinity, maxHeight: 1).foregroundColor(.white.opacity(max(0.12, pitchStyle.dividerAlpha)))
            Text(title.uppercased())
                .font(.labelSmall)
                .foregroundColor(Color(hex: "#FFD54A").opacity(0.85))
                .tracking(0.8)
                .fixedSize()
            Rectangle().frame(maxWidth: .infinity, maxHeight: 1).foregroundColor(.white.opacity(max(0.12, pitchStyle.dividerAlpha)))
        }
    }

    private func scoreboardTeamChip(_ color: Color?) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(color ?? Color.clear)
            .frame(width: 12, height: 12)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.white.opacity(color == .white ? 0.6 : 0.15), lineWidth: 1)
            )
    }

    private var nextPlayingFooter: some View {
        VStack(spacing: 10) {
            scoreboardDivider(title: NSLocalizedString("next_playing_teams", comment: ""))

            ForEach(viewModel.uiState.nextPlayingTeamsUiModelList.indices, id: \.self) { index in
                let nextTeams = viewModel.uiState.nextPlayingTeamsUiModelList[index]
                HStack(spacing: 6) {
                    if let leftTeam = nextTeams.leftTeam {
                        Text(leftTeam.name)
                            .font(.labelSmall)
                            .foregroundColor(.white.opacity(0.85))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        scoreboardTeamChip(leftTeam.color.color)
                    } else {
                        scoreboardTeamChip(nil)
                        Text("?")
                            .font(.labelSmall)
                            .foregroundColor(.white.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }

                    Text("–")
                        .font(.labelSmall)
                        .foregroundColor(.white.opacity(0.4))

                    if let rightTeam = nextTeams.rightTeam {
                        scoreboardTeamChip(rightTeam.color.color)
                        Text(rightTeam.name)
                            .font(.labelSmall)
                            .foregroundColor(.white.opacity(0.85))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text("?")
                            .font(.labelSmall)
                            .foregroundColor(.white.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        scoreboardTeamChip(nil)
                    }
                }
            }
        }
    }

    private var lastPlayedFooter: some View {
        VStack(spacing: 10) {
            scoreboardDivider(title: NSLocalizedString("last_played_games", comment: ""))

            ForEach(viewModel.uiState.lastPlayedGamesUiModelList) { game in
                HStack(spacing: 6) {
                    Text(game.leftTeamName)
                        .font(.labelSmall)
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    scoreboardTeamChip(game.leftTeamColor.color)

                    Text("\(game.leftTeamGoals) - \(game.rightTeamGoals)")
                        .font(.labelMedium)
                        .foregroundColor(.white.opacity(0.85))

                    scoreboardTeamChip(game.rightTeamColor.color)
                    Text(game.rightTeamName)
                        .font(.labelSmall)
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.send(.onLastPlayedGamesClicked)
        }
    }

    private var restFooter: some View {
        VStack(spacing: 10) {
            scoreboardDivider(title: NSLocalizedString("next_playing_teams", comment: ""))

            ForEach(viewModel.uiState.restTeamUiModelList, id: \.id) { teamUiModel in
                HStack(spacing: 6) {
                    scoreboardTeamChip(teamUiModel.color.color)
                    Text(teamUiModel.name)
                        .font(.labelSmall)
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    private func jerseyBadge(color: Color) -> some View {
        Image("ic_jersey")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundColor(color)
            .frame(width: 38, height: 38)
    }

    private func teamScoreView(name: String, color: Color, goals: Int, winCount: Int, isWinning: Bool, isLeft: Bool) -> some View {
        VStack(spacing: 10) {
            jerseyBadge(color: color)
                .overlay(alignment: .topTrailing) {
                    if winCount > 2 {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(hex: "#FFB020"))
                            .padding(4)
                            .background(Circle().fill(pitchStyle.mid))
                            .offset(x: 8, y: -6)
                    }
                }

            Text("\(goals)")
                .font(.custom("Montserrat-Bold", size: 52))
                .foregroundColor(.white)
                .monospacedDigit()
                .shadow(color: isWinning ? Color(hex: "#FFD54A").opacity(0.6) : .clear, radius: 12)

            Text(name)
                .font(.labelMedium)
                .foregroundColor(.white.opacity(0.85))
                .tracking(0.6)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    private var timerSection: some View {
        pitchCard {
            Button {
                viewModel.send(.onTimerClicked)
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.10))
                            .frame(width: 44, height: 44)
                        Circle()
                            .stroke(Color.white.opacity(0.25), lineWidth: 1)
                            .frame(width: 44, height: 44)
                        Image(systemName: viewModel.uiState.isTimerPlay ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                    }

                    Text(viewModel.timerValue)
                        .font(.custom("Montserrat-Bold", size: 34))
                        .foregroundColor(.white)
                        .monospacedDigit()
                        .padding(.trailing, 58)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(Color.white.opacity(pitchStyle.dividerAlpha))
                .frame(height: 1)

            let isLive = viewModel.uiState.liveGameUiModel?.isLive == true

            Button {
                viewModel.send(.onStartFinishButtonClicked)
            } label: {
                HStack(spacing: 8) {
                    Text(isLive
                         ? NSLocalizedString("finish_game", comment: "")
                         : NSLocalizedString("start_game", comment: ""))
                        .font(.titleMedium)
                        .tracking(0.4)
                }
                .foregroundColor(.white)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(
                        colors: isLive
                            ? [Color(hex: "#EC7063"), Color(hex: "#C0392B")]
                            : [AppColor.primary, Color(hex: "#155A22")],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var soundsSection: some View {
        let uiLimited = viewModel.uiState.uiLimited
        return VStack(alignment: .leading, spacing: 8) {

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(GameSounds.allCases, id: \.self) { sound in
                        let isLocked = uiLimited && sound != .dopTep && sound != .whistle && sound != .startMatch
                        Button {
                            if isLocked {
                                viewModel.send(.onLockedBlockClicked(source: AnalyticsSource.sounds))
                            } else {
                                viewModel.send(.onSoundClicked(sound: sound))
                            }
                        } label: {
                            Text(NSLocalizedString(sound.localizationKey, comment: ""))
                                .font(.labelSmall)
                                .foregroundColor(isLocked ? AppColor.outline : AppColor.onSurface)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(AppColor.surface)
                                .cornerRadius(8)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: true, vertical: false)
                                .overlay(alignment: .topTrailing) {
                                    if isLocked {
                                        Image(systemName: "lock.fill")
                                            .font(.caption2)
                                            .foregroundColor(AppColor.outline)
                                            .padding(4)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var functionsSection: some View {
        let uiLimited = viewModel.uiState.uiLimited
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(GameFunction.allCases, id: \.self) { function in
                let isLocked = (function == .bestPlayers || function == .champions || function == .history) && uiLimited
                Button {
                    if isLocked {
                        viewModel.send(.onLockedBlockClicked(source: function.lockedPaywallSource))
                    } else {
                        viewModel.send(.onFunctionClicked(function: function))
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: function.systemImage)
                            .frame(width: 24, height: 24)
                            .font(.titleLarge)
                        Text(NSLocalizedString(function.localizationKey, comment: ""))
                            .font(.labelMedium)
                        Spacer()
                        if isLocked {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .foregroundColor(AppColor.outline)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(AppColor.surface)
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .foregroundColor(isLocked ? AppColor.outline : (function == .delete ? Color(hex: "#EC7063") : AppColor.onSurface))
            }
        }
        .padding(.horizontal, 16)
    }

    /// Limited-version card, styled like `premiumInfoBlock` (soft gold card + gradient capsule).
    /// Tapping anywhere on it opens the paywall / activation flow.
    private var activationInfoBlock: some View {
        Button {
            viewModel.send(.onLockedBlockClicked(source: AnalyticsSource.activationBlock))
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                Text(NSLocalizedString("activation_orange_text", comment: ""))
                    .font(.labelMedium)
                    .foregroundColor(PaywallColor.greenDark)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 12) {
                    Text(viewModel.uiState.gameUiModel?.teamQuantity == .team2
                         ? NSLocalizedString("activation_green_text_team2", comment: "")
                         : NSLocalizedString("activation_green_text", comment: ""))
                        .font(.custom("Montserrat-Medium", size: 12))
                        .foregroundColor(PaywallColor.greenDark.opacity(0.7))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    gradientCapsuleLabel(NSLocalizedString("activation_button", comment: ""))
                }
            }
            .goldCardStyle()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 8) {

            if let game = viewModel.uiState.gameUiModel {
                VStack(alignment: .leading, spacing: 6) {
                    row(
                        title: NSLocalizedString("home_game_format", comment: ""),
                        value: game.gameFormat.rawValue
                    )

                    row(
                        title: NSLocalizedString("home_game_team_quantity", comment: ""),
                        value: "\(game.teamQuantity.rawValue)"
                    )

                    row(
                        title: NSLocalizedString("home_game_time", comment: ""),
                        value: "\(game.timeInMinutes) минут"
                    )

                    row(
                        title: NSLocalizedString("home_game_rule", comment: ""),
                        value: NSLocalizedString(game.gameRule.localizationKey, comment: "")
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<4, id: \.self) { _ in
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(AppColor.surfaceVariant)
                                .frame(width: 120, height: 14)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(AppColor.surfaceVariant)
                                .frame(width: 60, height: 12)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .shimmering()
            }
        }
        .padding(.horizontal, 16)
    }

    private func row(title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text(title)
                .font(.labelMedium)
                .foregroundColor(AppColor.onSurface)

            Text(value)
                .font(.labelSmall)
                .foregroundColor(AppColor.onSurface)
        }
    }

    // MARK: - Teams Leaderboard
    
    /// Once the free limit is used up the table is replaced by a fixed-size lock block (as on Android).
    private var teamsLeaderboard: some View {
        Group {
            if viewModel.uiState.uiLimited {
                LockedResultsBlock(text: NSLocalizedString("team_result_limited_text", comment: "")) {
                    viewModel.send(.onLockedBlockClicked(source: AnalyticsSource.teamsTable))
                }
            } else {
                teamsLeaderboardTable
            }
        }
        .padding(.horizontal, 16)
    }

    private var teamsLeaderboardTable: some View {
        VStack(alignment: .leading, spacing: 8) {

            HStack(alignment: .top, spacing: 8) {
                // Place
                statColumn(
                    header: "#",
                    values: viewModel.uiState.teamUiModelList.enumerated().map { ("\($0.offset + 1)", nil) }
                )

                // Team name (flexible)
                VStack(alignment: .leading, spacing: 8) {
                    Text(NSLocalizedString("team", comment: ""))
                        .font(.labelSmall)
                        .foregroundColor(AppColor.outline)
                        .lineLimit(1)
                        .tableRowHeight()

                    ForEach(viewModel.uiState.teamUiModelList, id: \.id) { team in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(team.color.color)
                                .frame(width: 16, height: 16)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(team.color == .white ? AppColor.surfaceVariant : Color.clear, lineWidth: 1)
                                )
                            
                            ZStack(alignment: .center) {
                                Text(team.name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .font(.labelSmall)
                                    .foregroundColor(.clear)
                                    .lineLimit(1)
                                
                                Text(team.name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .font(.labelSmall)
                                    .foregroundColor(AppColor.onSurface)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                        .tableRowHeight()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Stats columns
                TeamResultColumn(
                    header: NSLocalizedString("games_short", comment: ""),
                    teams: viewModel.uiState.teamUiModelList,
                    option: .games,
                    onTeamResultClicked: { viewModel.send(.onTeamResultClicked(teamResultUiModel: $0)) }
                )
                TeamResultColumn(
                    header: NSLocalizedString("wins_short", comment: ""),
                    teams: viewModel.uiState.teamUiModelList,
                    option: .wins,
                    onTeamResultClicked: { viewModel.send(.onTeamResultClicked(teamResultUiModel: $0)) }
                )
                TeamResultColumn(
                    header: NSLocalizedString("draws_short", comment: ""),
                    teams: viewModel.uiState.teamUiModelList,
                    option: .draws,
                    onTeamResultClicked: { viewModel.send(.onTeamResultClicked(teamResultUiModel: $0)) }
                )
                TeamResultColumn(
                    header: NSLocalizedString("loses_short", comment: ""),
                    teams: viewModel.uiState.teamUiModelList,
                    option: .loses,
                    onTeamResultClicked: { viewModel.send(.onTeamResultClicked(teamResultUiModel: $0)) }
                )
                TeamGoalsResultColumn(
                    header: NSLocalizedString("goals_short", comment: ""),
                    teams: viewModel.uiState.teamUiModelList,
                    onTeamResultClicked: { viewModel.send(.onTeamResultClicked(teamResultUiModel: $0)) }
                )
                statColumn(
                    header: NSLocalizedString("goal_difference_short", comment: ""),
                    values: viewModel.uiState.teamUiModelList.map {
                        ($0.goalsDifference > 0 ? "+\($0.goalsDifference)" : "\($0.goalsDifference)", nil)
                    }
                )
                TeamResultColumn(
                    header: NSLocalizedString("points_short", comment: ""),
                    teams: viewModel.uiState.teamUiModelList,
                    option: .points,
                    onTeamResultClicked: { viewModel.send(.onTeamResultClicked(teamResultUiModel: $0)) }
                )
            }
            .padding(12)
            .background(AppColor.surface)
            .cornerRadius(12)
        }
    }

    private func statColumn(header: String, values: [(String, Font?)]) -> some View {
        VStack(spacing: 8) {
            Text(header)
                .font(.labelSmall)
                .foregroundColor(AppColor.outline)
                .tableRowHeight()

            ForEach(Array(values.enumerated()), id: \.offset) { _, item in
                Text(item.0)
                    .font(item.1 ?? .labelSmall)
                    .foregroundColor(AppColor.onSurface)
                    .tableRowHeight()
            }
        }
    }

    private func playerStatColumn(
        header: String,
        players: [PlayerUiModel],
        valuePath: KeyPath<PlayerUiModel, Int>,
        option: TeamOption
    ) -> some View {
        VStack(spacing: 8) {
            Text(header)
                .font(.labelSmall)
                .foregroundColor(AppColor.outline)
                .tableRowHeight()

            let font = if option == .goal {
                Font.labelLarge
            } else {
                Font.labelSmall
            }
            
            ForEach(players, id: \.id) { player in
                Text("\(player[keyPath: valuePath])")
                    .font(font)
                    .foregroundColor(AppColor.onSurface)
                    .tableRowHeight()
                    .onTapGesture {
                        viewModel.send(
                            .onPlayerResultClicked(
                                playerResultUiModel: PlayerResultUiModel(
                                    playerUiModel: player,
                                    option: option
                                )
                            )
                        )
                    }
            }
        }
    }
    
    // MARK: - Players Leaderboard

    /// Once the free limit is used up the table is replaced by a fixed-size lock block (as on Android).
    private var playersLeaderboard: some View {
        Group {
            if viewModel.uiState.uiLimited {
                LockedResultsBlock(text: NSLocalizedString("player_result_limited_text", comment: "")) {
                    viewModel.send(.onLockedBlockClicked(source: AnalyticsSource.playersTable))
                }
            } else {
                playersLeaderboardTable
            }
        }
        .padding(.horizontal, 16)
    }

    private var playersLeaderboardTable: some View {
        VStack(alignment: .leading) {
            
            HStack(alignment: .top, spacing: 8) {
                // Place
                statColumn(
                    header: "#",
                    values: viewModel.uiState.playerUiModelList.enumerated().map { ("\($0.offset + 1)", nil) }
                )

                // Player name (flexible)
                VStack(alignment: .leading, spacing: 8) {
                    Text(NSLocalizedString("player", comment: ""))
                        .font(.labelSmall)
                        .foregroundColor(AppColor.outline)
                        .lineLimit(1)
                        .tableRowHeight()

                    ForEach(viewModel.uiState.playerUiModelList, id: \.id) { player in
                        HStack(spacing: 6) {
                            PlayerTeamBadge(teamColor: player.teamColor, number: player.number)

                            ZStack(alignment: .center) {
                                Text(player.name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .font(.labelSmall)
                                    .foregroundColor(.clear)
                                    .lineLimit(1)

                                Text(player.name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .font(.labelSmall)
                                    .foregroundColor(AppColor.onSurface)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                        .tableRowHeight()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Stat columns (tappable)
                playerStatColumn(
                    header: NSLocalizedString("goals_icon", comment: ""),
                    players: viewModel.uiState.playerUiModelList,
                    valuePath: \.goals,
                    option: .goal
                )
                playerStatColumn(
                    header: NSLocalizedString("assists_icon", comment: ""),
                    players: viewModel.uiState.playerUiModelList,
                    valuePath: \.assists,
                    option: .assist
                )
                if !hiddenStatOptions.contains(.save) {
                    playerStatColumn(
                        header: NSLocalizedString("saves_icon", comment: ""),
                        players: viewModel.uiState.playerUiModelList,
                        valuePath: \.saves,
                        option: .save
                    )
                }
                if !hiddenStatOptions.contains(.tackle) {
                    playerStatColumn(
                        header: NSLocalizedString("tackles_icon", comment: ""),
                        players: viewModel.uiState.playerUiModelList,
                        valuePath: \.tackles,
                        option: .tackle
                    )
                }
                if !hiddenStatOptions.contains(.dribble) {
                    playerStatColumn(
                        header: NSLocalizedString("dribbles_icon", comment: ""),
                        players: viewModel.uiState.playerUiModelList,
                        valuePath: \.dribbles,
                        option: .dribble
                    )
                }
                if !hiddenStatOptions.contains(.shot) {
                    playerStatColumn(
                        header: NSLocalizedString("shots_icon", comment: ""),
                        players: viewModel.uiState.playerUiModelList,
                        valuePath: \.shots,
                        option: .shot
                    )
                }
                if !hiddenStatOptions.contains(.pass) {
                    playerStatColumn(
                        header: NSLocalizedString("passes_icon", comment: ""),
                        players: viewModel.uiState.playerUiModelList,
                        valuePath: \.passes,
                        option: .pass
                    )
                }
                if !hiddenStatOptions.contains(.yellowCard) {
                    playerStatColumn(
                        header: NSLocalizedString("player_result_yellow_card", comment: ""),
                        players: viewModel.uiState.playerUiModelList,
                        valuePath: \.yellowCards,
                        option: .yellowCard
                    )
                }
                if !hiddenStatOptions.contains(.redCard) {
                    playerStatColumn(
                        header: NSLocalizedString("player_result_red_card", comment: ""),
                        players: viewModel.uiState.playerUiModelList,
                        valuePath: \.redCards,
                        option: .redCard
                    )
                }
            }
            .padding(12)

            Button {
                showCustomizeColumnsSheet = true
            } label: {
                Text(NSLocalizedString("customize_columns", comment: ""))
                    .font(.labelSmall)
                    .foregroundColor(AppColor.outline)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.bottom, 12)
        }
        .background(AppColor.surface)
        .cornerRadius(12)
    }

    private func openActivationScreen(source: String, fromLimit: Bool) {
        activationSource = source
        activationFromLimit = fromLimit
        showActivationScreen = true
    }

    private func handleEffect(_ effect: GameEffect?) {
        guard let effect = effect else { return }
        viewModel.effect = nil

        switch effect {
        case .closeScreen:
            dismiss()
        case .closeScreenWithResult:
            dismiss()
        case .openUpdateGame(let gameId):
            updateGameId = gameId
            showAddGameScreen = true
        case .openGameResultsScreen(let gameId):
            gameResultsGameId = gameId
            showGameResultsScreen = true
        case .openSoundSettingsScreen:
            showSoundSettingsScreen = true
        case .showOptionPlayersBottomSheet(let optionPlayers):
            teamActionPage = .players(optionPlayers)
            if !showTeamActionSheet {
                showTeamActionSheet = true
            }
        case .showPlayerResultBottomSheet(let playerResult):
            currentPlayerResult = playerResult
            showPlayerResultSheet = true
        case .showTeamResultBottomSheet(let teamResult):
            currentTeamResult = teamResult
            showTeamResultSheet = true
        case .showLiveGameResultBottomSheet(let liveGameResult):
            currentLiveGameResult = liveGameResult
            showLiveGameResultSheet = true
        case .showStayTeamSelectionBottomSheet:
            showStayTeamSheet = true
        case .showDeleteGameConfirmationBottomSheet:
            showDeleteConfirmation = true
        case .showClearResultsConfirmationBottomSheet:
            showClearResultsConfirmation = true
        case .showFinishGameConfirmationBottomSheet:
            showFinishGameConfirmation = true
        case .showGoBackConfirmationBottomSheet:
            showGoBackConfirmation = true
        case .showGameInfoBottomSheet:
            showGameInfoSheet = true
        case .openPaywall(let source):
            openActivationScreen(source: source, fromLimit: viewModel.uiState.uiLimited)
        case .openLimitPaywall:
            openActivationScreen(source: AnalyticsSource.limitAuto, fromLimit: true)
        case .openActivatedScreen:
            openActivationScreen(source: AnalyticsSource.game, fromLimit: false)
        case .showBestPlayersBottomSheet(let bestPlayers):
            currentBestPlayers = bestPlayers
            showBestPlayersSheet = true
        case .showChampionsBottomSheet(let champions):
            currentChampions = champions
            showChampionsSheet = true
        case .showGameHistorySheet(let history):
            currentGameHistory = history
            showGameHistorySheet = true
        case .showSnackbar(let message):
            viewModel.snackbarMessage = message
        }
    }

    @ViewBuilder
    private var teamActionSheetContent: some View {
        if let liveGame = viewModel.uiState.liveGameUiModel {
            switch teamActionPage {
            case .options:
                TeamOptionsDropdown(
                    teamName: teamActionSide == .left ? liveGame.leftTeamName : liveGame.rightTeamName,
                    teamColor: (teamActionSide == .left ? liveGame.leftTeamColor : liveGame.rightTeamColor).color,
                    hiddenOptions: hiddenStatOptions,
                    onOptionSelected: { option in
                        if teamActionSide == .left {
                            viewModel.send(.onLeftTeamOptionSelected(option: option))
                        } else {
                            viewModel.send(.onRightTeamOptionSelected(option: option))
                        }
                    },
                    onDismiss: {
                        if teamActionSide == .left {
                            viewModel.send(.onLeftTeamOptionSelected(option: nil))
                        } else {
                            viewModel.send(.onRightTeamOptionSelected(option: nil))
                        }
                        showTeamActionSheet = false
                    }
                )
                .presentationDetents([.medium])
            case .players(let optionPlayers):
                OptionPlayersSheet(
                    optionPlayers: optionPlayers,
                    onPlayerSelected: { player in
                        viewModel.send(.onOptionPlayersSelected(
                            teamId: optionPlayers.teamId,
                            playerUiModel: player,
                            option: optionPlayers.option
                        ))
                        showTeamActionSheet = false
                    },
                    onAutoGoalSelected: {
                        viewModel.send(.onOptionPlayersAutoGoalSelected(teamId: optionPlayers.teamId))
                        showTeamActionSheet = false
                    },
                    onDismiss: { showTeamActionSheet = false }
                )
                .presentationDetents([.medium])
            }
        }
    }
}

/// A short-sleeve football kit silhouette: rounded V-collar, softly curved
/// sleeve ends, gently tapered torso — traced clockwise from the neckline.
/// Also used by the game cards on HomeScreen.
struct ScoreboardBackground: View {
    let surface: PitchSurface

    var body: some View {
        let style = surface.style
        ZStack {
            LinearGradient(
                colors: [style.dark, style.mid, style.deep],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            switch surface {
            case .grass:
                GeometryReader { geo in
                    let stripeCount = 8
                    let stripeWidth = geo.size.width / CGFloat(stripeCount)
                    HStack(spacing: 0) {
                        ForEach(0..<stripeCount, id: \.self) { index in
                            Rectangle()
                                .fill(Color.white.opacity(index.isMultiple(of: 2) ? 0.025 : 0))
                                .frame(width: stripeWidth)
                        }
                    }
                }
            case .parquet:
                ParquetPattern()
            }
        }
    }
}

private struct ParquetPattern: View {
    private static let woodLight = Color(hex: "#FFF0D2")
    private static let woodShadow = Color(hex: "#281400")
    private static let woodGrain = Color(hex: "#FFEBC8")
    private static let lampLight = Color(hex: "#FFF8E6")

    var body: some View {
        Canvas { context, size in
            let stripHeight: CGFloat = 7
            let rows = Int((size.height / stripHeight).rounded(.up))
            var seams = Path()
            var joints = Path()
            var grain = Path()

            for row in 0..<rows {
                let top = CGFloat(row) * stripHeight
                let tone = (Self.pseudoRandom(row * 3 + 1) - 0.5) * 0.07
                context.fill(
                    Path(CGRect(x: 0, y: top, width: size.width, height: stripHeight)),
                    with: .color(tone > 0 ? Self.woodLight.opacity(tone) : Self.woodShadow.opacity(-tone))
                )

                seams.move(to: CGPoint(x: 0, y: top))
                seams.addLine(to: CGPoint(x: size.width, y: top))

                var jointX = Self.pseudoRandom(row * 7 + 3) * 300
                while jointX < size.width {
                    joints.move(to: CGPoint(x: jointX, y: top))
                    joints.addLine(to: CGPoint(x: jointX, y: top + stripHeight))
                    jointX += 260 + Self.pseudoRandom(row * 11 + Int(jointX)) * 240
                }

                for line in 0..<2 {
                    let grainY = top + stripHeight * (0.3 + 0.4 * Self.pseudoRandom(row * 5 + line))
                    grain.move(to: CGPoint(x: 0, y: grainY))
                    var x: CGFloat = 40
                    while x <= size.width + 40 {
                        grain.addLine(to: CGPoint(x: x, y: grainY + sin(x / 90 + CGFloat(row)) * 0.8))
                        x += 40
                    }
                }
            }

            context.stroke(seams, with: .color(.black.opacity(0.06)), lineWidth: 0.75)
            context.stroke(joints, with: .color(.black.opacity(0.045)), lineWidth: 0.75)
            context.stroke(grain, with: .color(Self.woodGrain.opacity(0.035)), lineWidth: 0.6)

            let bounds = Path(CGRect(origin: .zero, size: size))
            context.fill(
                bounds,
                with: .linearGradient(
                    Gradient(colors: [.clear, Color.white.opacity(0.08), .clear]),
                    startPoint: CGPoint(x: size.width * 0.2, y: 0),
                    endPoint: CGPoint(x: size.width * 0.65, y: size.height)
                )
            )
            for (centerX, centerY, radius, alpha) in [(0.25, 0.18, 0.55, 0.16), (0.78, 0.12, 0.45, 0.12)] {
                context.fill(
                    bounds,
                    with: .radialGradient(
                        Gradient(colors: [Self.lampLight.opacity(alpha), .clear]),
                        center: CGPoint(x: size.width * centerX, y: size.height * centerY),
                        startRadius: 0,
                        endRadius: size.height * radius
                    )
                )
            }
        }
    }

    private static func pseudoRandom(_ seed: Int) -> CGFloat {
        var x = Int32(truncatingIfNeeded: seed)
        x = (x << 13) ^ x
        x = x &* (x &* x &* 15731 &+ 789221) &+ 1376312589
        return CGFloat(x & 0x7fffffff) / 2147483647
    }
}

/// Decorative pitch halfway-line + center circle, meant to sit behind the
/// score row only so it always stays centered on `centerDivider` regardless
/// of which optional sections (streak row, next/rest team footers) render
/// below it and change the card's overall height.
/// Sweeps a soft highlight across `content`, masked to its own shape so the
/// glow only travels over the placeholder bars themselves. Driven off
/// `TimelineView` rather than a toggled `@State` value, so — unlike a
/// `.animation(_:value:)`-based loop — it can't get stuck mid-cycle if the
/// view is torn down and rebuilt while already mid-animation.
private struct ShimmerModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .overlay {
                TimelineView(.animation) { timeline in
                    GeometryReader { geo in
                        let cycle = 1.4
                        let phase = timeline.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: cycle) / cycle
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.35), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geo.size.width * 0.5)
                        .offset(x: -geo.size.width * 0.5 + CGFloat(phase) * geo.size.width * 1.5)
                    }
                }
                .mask(content)
            }
    }
}

private extension View {
    func shimmering() -> some View {
        modifier(ShimmerModifier())
    }
}

private struct PitchCenterMark: View {
    let alpha: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(alpha), lineWidth: 1.5)
                .frame(width: 130, height: 130)

            Rectangle()
                .fill(Color.white.opacity(alpha))
                .frame(width: 1.5)
        }
    }
}

// MARK: - Gold card style

private struct GoldCardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(
                LinearGradient(
                    colors: [PaywallColor.gold.opacity(0.28), PaywallColor.gold.opacity(0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(PaywallColor.gold.opacity(0.7), lineWidth: 1)
            )
    }
}

private extension View {
    /// Soft gold card shared by the premium / limited-version blocks on the game screen.
    func goldCardStyle() -> some View {
        modifier(GoldCardStyle())
    }
}

private extension GameFunction {
    /// Paywall source for a locked function (only best players, champions and history are ever locked).
    var lockedPaywallSource: String {
        switch self {
        case .bestPlayers: return AnalyticsSource.bestPlayers
        case .champions: return AnalyticsSource.champions
        case .history: return AnalyticsSource.history
        default: return AnalyticsSource.game
        }
    }
}
