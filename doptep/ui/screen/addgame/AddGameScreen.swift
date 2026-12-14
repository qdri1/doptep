//
//  AddGameScreen.swift
//  doptep
//

import SwiftUI

struct AddGameScreen: View {
    @StateObject private var viewModel: AddGameViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: AddGameViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    @State private var showColorsSheet = false
    @State private var showRulesSheet = false
    @State private var showTimeInfo = false
    @FocusState private var focusedField: Field?
    @FocusState private var focusedPlayerNumberField: PlayerNumberField?

    private enum Field: Hashable {
        case gameName, gameTime, teamName, player(Int)
    }
    
    private enum PlayerNumberField: Hashable {
        case playerNumber(Int)
    }

    private var nextField: Field? {
        switch focusedField {
        case .gameName: return .gameTime
        case .gameTime: return .teamName
        case .teamName: return playerFieldsCount > 0 ? .player(0) : nil
        case .player(let index): return index < playerFieldsCount - 1 ? .player(index + 1) : nil
        case nil: return nil
        }
    }
    
    private var nextPlayerNumberField: PlayerNumberField? {
        switch focusedPlayerNumberField {
        case .playerNumber(let index): return index < playerFieldsCount - 1 ? .playerNumber(index + 1) : nil
        case nil: return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    gameNameField
                    timeField

                    pitchSurfaceSection
                    gameFormatSection
                    if viewModel.screenStateType == .add {
                        teamQuantitySection
                    }
                    gameRulesSection

                    teamsTabView
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                if let next = nextField {
                    Button(NSLocalizedString("keyboard_next", comment: "")) {
                        focusedField = next
                    }
                }
                if let field = focusedField {
                    if field == .gameTime || field == .player(playerFieldsCount - 1) {
                        Button(NSLocalizedString("keyboard_done", comment: "")) {
                            focusedField = nil
                        }
                    }
                }
                if let nextPlayerNumber = nextPlayerNumberField {
                    Button(NSLocalizedString("keyboard_next", comment: "")) {
                        focusedPlayerNumberField = nextPlayerNumber
                    }
                }
                if let field = focusedPlayerNumberField, field == .playerNumber(playerFieldsCount - 1) {
                    Button(NSLocalizedString("keyboard_done", comment: "")) {
                        focusedPlayerNumberField = nil
                    }
                }
            }
        }
        .background(AppColor.background)
        .navigationBarHidden(true)
        .enableSwipeBack(onSwipeBackBegan: dismissKeyboard)
        .sheet(isPresented: $showColorsSheet) {
            teamColorsSheet
        }
        .sheet(isPresented: $showRulesSheet) {
            GameRulesSheet(rules: currentRules, selectedRule: viewModel.gameRuleState)
        }
        .snackbar(message: $viewModel.snackbarMessage)
        .onAppear { viewModel.onScreenAppeared() }
        .onDisappear { viewModel.onScreenDisappeared() }
        .onChange(of: viewModel.effect) { _, effect in
            handleEffect(effect)
        }
    }

    private func dismissKeyboard() {
        focusedField = nil
        focusedPlayerNumberField = nil
    }

    private var topBar: some View {
        HStack {
            Button {
                dismissKeyboard()
                viewModel.send(.closeScreen)
            } label: {
                Image(systemName: "arrow.left")
                    .font(.titleLarge)
                    .foregroundColor(AppColor.onSurface)
            }

            Text(viewModel.screenStateType == .add
                 ? NSLocalizedString("add_game", comment: "")
                 : NSLocalizedString("update_game", comment: ""))
                .font(.titleMedium)
                .foregroundColor(AppColor.onSurface)
                .frame(maxWidth: .infinity)

            Button {
                dismissKeyboard()
                viewModel.send(.onFinishClicked)
            } label: {
                Text(NSLocalizedString("done", comment: ""))
                    .font(.bodyLarge)
                    .foregroundColor(AppColor.primary)
            }
        }
        .padding()
        .background(AppColor.surface)
        .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: 2)
        .zIndex(1)
    }

    private var gameNameField: some View {
        TextField("", text: Binding(
            get: { viewModel.gameNameFieldState },
            set: { viewModel.send(.onGameTextValueChanged(value: $0)) }
        ), prompt: Text(NSLocalizedString("game_name", comment: "")).foregroundColor(AppColor.outline))
        .textFieldStyle(RoundedTextFieldStyle())
        .focused($focusedField, equals: .gameName)
        .submitLabel(.done)
        .overlay(alignment: .trailing) {
            if !viewModel.gameNameFieldState.isEmpty {
                Button { viewModel.send(.onGameTextValueChanged(value: "")) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(AppColor.onSurfaceVariant)
                }
                .padding(.trailing, 16)
            }
        }
        .padding()
    }

    private var timeField: some View {
        HStack(spacing: 4) {
            TextField("", text: Binding(
                get: { viewModel.timeInMinuteFieldState },
                set: { viewModel.send(.onTimeTextValueChanged(value: $0)) }
            ), prompt: Text(NSLocalizedString("game_time", comment: "")).foregroundColor(AppColor.outline))
            .keyboardType(.numberPad)
            .textFieldStyle(RoundedTextFieldStyle())
            .focused($focusedField, equals: .gameTime)
            .submitLabel(.done)
            .overlay(alignment: .trailing) {
                if !viewModel.timeInMinuteFieldState.isEmpty {
                    Button { viewModel.send(.onTimeTextValueChanged(value: "")) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(AppColor.onSurfaceVariant)
                    }
                    .padding(.trailing, 16)
                }
            }

            Button {
                dismissKeyboard()
                showTimeInfo = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 22))
                    .foregroundColor(AppColor.onSurface)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal)
        .alert(NSLocalizedString("game_time", comment: ""), isPresented: $showTimeInfo) {
            Button(NSLocalizedString("close", comment: ""), role: .cancel) {}
        } message: {
            Text(NSLocalizedString("game_time_hint", comment: ""))
        }
    }

    private var pitchSurfaceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(NSLocalizedString("pitch_surface", comment: ""))
                .font(.bodyMedium)
                .foregroundColor(AppColor.onSurface)
                .padding(.horizontal)
                .padding(.top)

            HStack(spacing: 24) {
                ForEach(PitchSurface.allCases, id: \.self) { pitchSurface in
                    let isSelected = pitchSurface == viewModel.pitchSurfaceState
                    HStack {
                        RadioButton(isSelected: isSelected) {
                            viewModel.send(.onPitchSurfaceSelected(pitchSurface: pitchSurface))
                        }
                        Text(NSLocalizedString(pitchSurface.localizationKey, comment: ""))
                            .font(.bodyMedium)
                            .foregroundColor(isSelected ? AppColor.primary : AppColor.outline)
                            .onTapGesture {
                                viewModel.send(.onPitchSurfaceSelected(pitchSurface: pitchSurface))
                            }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surface)
        .padding(.top)
    }

    private var gameFormatSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(NSLocalizedString("game_format", comment: ""))
                .font(.bodyMedium)
                .foregroundColor(AppColor.onSurface)
                .padding(.horizontal)
                .padding(.top)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(GameFormat.allCases, id: \.self) { format in
                        VStack {
                            Text(format.rawValue)
                                .font(.bodyMedium)
                                .foregroundColor(format == viewModel.gameFormatState ? AppColor.primary : AppColor.outline)
                            
                            RadioButton(isSelected: format == viewModel.gameFormatState) {
                                viewModel.send(.onGameFormatSelected(format: format))
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
        }
        .background(AppColor.surface)
        .padding(.top)
    }

    private var teamQuantitySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(NSLocalizedString("team_quantity", comment: ""))
                .font(.bodyMedium)
                .foregroundColor(AppColor.onSurface)
                .padding(.horizontal)
                .padding(.top)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(TeamQuantity.allCases, id: \.self) { quantity in
                        TeamQuantityItem(
                            quantity: quantity,
                            isSelected: quantity == viewModel.teamQuantityState,
                            onSelect: {
                                viewModel.send(.onTeamQuantitySelected(teamQuantity: quantity))
                            }
                        )
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
        }
        .background(AppColor.surface)
        .padding(.top)
    }

    private var gameRulesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(NSLocalizedString("game_rules", comment: ""))
                .font(.bodyMedium)
                .foregroundColor(AppColor.onSurface)
                .padding(.horizontal)
                .padding(.top)

            if viewModel.gameRuleState is GameRuleTeamManual {
                Text(NSLocalizedString("game_rule_description_manual", comment: ""))
                    .font(.bodySmall)
                    .foregroundColor(AppColor.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(currentRules, id: \.localizationKey) { rule in
                        HStack {
                            RadioButton(isSelected: areRulesEqual(rule, viewModel.gameRuleState)) {
                                viewModel.send(.onGameRuleSelected(rule: rule))
                            }
                            Text(NSLocalizedString(rule.localizationKey, comment: ""))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .font(.bodyMedium)
                                .foregroundColor(areRulesEqual(rule, viewModel.gameRuleState) ? AppColor.primary : AppColor.outline)
                                .onTapGesture {
                                    viewModel.send(.onGameRuleSelected(rule: rule))
                                }
                        }
                        .padding(.horizontal)
                    }

                    Divider()
                        .frame(height: 1)
                        .overlay(AppColor.background)
                        .padding(.horizontal, 16)
                
                    Button {
                        showRulesSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 16, weight: .semibold))
                            Text(NSLocalizedString("game_rules_info", comment: ""))
                                .font(.labelLarge)
                        }
                        .foregroundColor(AppColor.onSurface)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom)
            }
        }
        .frame(maxWidth: .infinity)
        .background(AppColor.surface)
        .padding(.top)
    }

    private var currentRules: [GameRule] {
        switch viewModel.gameRuleState {
        case is GameRuleTeam2:
            return GameRuleTeam2.allCases
        case is GameRuleTeam3:
            return GameRuleTeam3.allCases
        case is GameRuleTeam4:
            return GameRuleTeam4.allCases
        case is GameRuleTeamManual:
            return GameRuleTeamManual.allCases
        default:
            return GameRuleTeam3.allCases
        }
    }

    private func areRulesEqual(_ lhs: GameRule, _ rhs: GameRule) -> Bool {
        lhs.localizationKey == rhs.localizationKey
    }

    private var teamsTabView: some View {
        VStack(spacing: 0) {
            tabBar
            tabContent
        }
        .padding(.top)
    }

    @ViewBuilder
    private var tabBar: some View {
        // Up to 4 teams the tabs fit the screen width; with more they scroll.
        if viewModel.teamQuantityState.isManual {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(0..<viewModel.teamQuantityState.rawValue, id: \.self) { index in
                            teamTab(index: index)
                                .frame(minWidth: 72)
                                .id(index)
                        }
                    }
                }
                .onChange(of: viewModel.selectedTeamTabIndex) { _, index in
                    withAnimation { proxy.scrollTo(index, anchor: .center) }
                }
            }
            .padding(.top)
            .background(AppColor.surface)
        } else {
            HStack(spacing: 0) {
                ForEach(0..<viewModel.teamQuantityState.rawValue, id: \.self) { index in
                    teamTab(index: index)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top)
            .background(AppColor.surface)
        }
    }

    private func teamTab(index: Int) -> some View {
        Button {
            viewModel.send(.onTeamTabClicked(tabIndex: index))
        } label: {
            VStack(spacing: 12) {
                Text(String(format: NSLocalizedString("team_number", comment: ""), "\(index + 1)"))
                    .font(.bodyMedium)
                    .foregroundColor(viewModel.selectedTeamTabIndex == index ? AppColor.primary : AppColor.onSurface)
                Rectangle()
                    .fill(viewModel.selectedTeamTabIndex == index ? AppColor.primary : Color.clear)
                    .frame(height: 2)
            }
        }
    }

    private var tabContent: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                teamColorButton
                teamNameField
            }

            ForEach(0..<playerFieldsCount, id: \.self) { fieldIndex in
                playerField(at: fieldIndex)
            }

            addPlayerButton
        }
        .padding()
    }

    private var playerFieldsCount: Int {
        guard viewModel.selectedTeamTabIndex < viewModel.playersTextFields.count else { return 0 }
        return viewModel.playersTextFields[viewModel.selectedTeamTabIndex].count
    }

    private var teamColorButton: some View {
        Button {
            viewModel.send(.onTeamColorClicked)
        } label: {
            RoundedRectangle(cornerRadius: 16)
                .fill(currentTeamColor)
                .frame(width: 56, height: 56)
        }
    }

    private var currentTeamColor: Color {
        guard viewModel.selectedTeamTabIndex < viewModel.teamColors.count else {
            return TeamColor.red.color
        }
        return viewModel.teamColors[viewModel.selectedTeamTabIndex].color
    }

    private var teamNameField: some View {
        let binding = Binding<String>(
            get: {
                guard viewModel.selectedTeamTabIndex < viewModel.teamNameFields.count else { return "" }
                return viewModel.teamNameFields[viewModel.selectedTeamTabIndex]
            },
            set: { newValue in
                viewModel.send(.onTeamNameValueChanged(tabIndex: viewModel.selectedTeamTabIndex, value: newValue))
            }
        )

        return TextField("", text: binding, prompt: Text(NSLocalizedString("team_name", comment: "")).foregroundColor(AppColor.outline))
            .textFieldStyle(RoundedTextFieldStyle())
            .focused($focusedField, equals: .teamName)
            .submitLabel(.done)
            .overlay(alignment: .trailing) {
                if !binding.wrappedValue.isEmpty {
                    Button { binding.wrappedValue = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(AppColor.onSurfaceVariant)
                    }
                    .padding(.trailing, 16)
                }
            }
    }

    private func playerField(at fieldIndex: Int) -> some View {
        let tabIndex = viewModel.selectedTeamTabIndex
        let nameBinding = Binding<String>(
            get: {
                guard tabIndex < viewModel.playersTextFields.count,
                      fieldIndex < viewModel.playersTextFields[tabIndex].count else { return "" }
                return viewModel.playersTextFields[tabIndex][fieldIndex]
            },
            set: { newValue in
                viewModel.send(.onPlayerNameValueChanged(tabIndex: tabIndex, fieldIndex: fieldIndex, value: newValue))
            }
        )
        let numberBinding = Binding<String>(
            get: {
                guard tabIndex < viewModel.playersNumberFields.count,
                      fieldIndex < viewModel.playersNumberFields[tabIndex].count else { return "" }
                return viewModel.playersNumberFields[tabIndex][fieldIndex]
            },
            set: { newValue in
                if newValue.count <= 2 {
                    viewModel.send(.onPlayerNumberValueChanged(tabIndex: tabIndex, fieldIndex: fieldIndex, value: newValue))
                }
            }
        )

        return HStack(spacing: 8) {
            TextField("", text: numberBinding, prompt: Text("№").foregroundColor(AppColor.outline))
                .keyboardType(.numberPad)
                .textFieldStyle(RoundedNumberFieldStyle())
                .focused($focusedPlayerNumberField, equals: .playerNumber(fieldIndex))

            TextField(
                "",
                text: nameBinding,
                prompt: Text(String(format: NSLocalizedString("player_number", comment: ""), "\(fieldIndex + 1)")).foregroundColor(AppColor.outline)
            )
            .textFieldStyle(RoundedTextFieldStyle())
            .focused($focusedField, equals: .player(fieldIndex))
            .submitLabel(.done)
            .overlay(alignment: .trailing) {
                if !nameBinding.wrappedValue.isEmpty {
                    Button { nameBinding.wrappedValue = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(AppColor.onSurfaceVariant)
                    }
                    .padding(.trailing, 16)
                }
            }
        }
    }

    private var addPlayerButton: some View {
        Button {
            viewModel.send(.onAddPlayerClicked(tabIndex: viewModel.selectedTeamTabIndex))
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                Text(NSLocalizedString("add_player", comment: ""))
                    .font(.bodyLarge)
            }
            .foregroundColor(AppColor.onPrimary)
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
            .background(AppColor.primary)
            .clipShape(Capsule())
        }
        .buttonStyle(PressableCardStyle())
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    private var teamColorsSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(NSLocalizedString("choose_team_color", comment: ""))
                .font(.titleMedium)
                .padding(.horizontal)
                .padding(.top)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TeamColor.allCases, id: \.self) { color in
                        Button {
                            viewModel.send(.onTeamColorSelected(color: color))
                            showColorsSheet = false
                        } label: {
                            RoundedRectangle(cornerRadius: 16)
                                .fill(color.color)
                                .frame(width: 56, height: 56)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                                )
                        }
                    }
                }
                .padding(.horizontal)
            }

            Spacer()
                .frame(height: 32)
        }
        .presentationDetents([.height(150)])
    }

    private func handleEffect(_ effect: AddGameEffect?) {
        guard let effect = effect else { return }
        viewModel.effect = nil

        switch effect {
        case .showColorsBottomSheet:
            showColorsSheet = true
        case .showSnackbar(let message):
            viewModel.snackbarMessage = message
        case .openGameScreen:
            dismiss()
        case .closeScreen:
            dismiss()
        case .closeScreenWithResult:
            dismiss()
        }
    }
}

struct RoundedNumberFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.bodySmall)
            .foregroundColor(AppColor.onSurface)
            .multilineTextAlignment(.center)
            .padding(.vertical, 16)
            .frame(width: 56)
            .background(AppColor.surface)
            .cornerRadius(16)
    }
}

struct RoundedTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.bodySmall)
            .foregroundColor(AppColor.onSurface)
            .padding(.leading, 16)
            .padding(.trailing, 56)
            .padding(.vertical, 16)
            .background(AppColor.surface)
            .cornerRadius(16)
    }
}

struct RadioButton: View {
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .stroke(isSelected ? AppColor.primary : AppColor.outline, lineWidth: 2)
                .frame(width: 20, height: 20)
                .overlay(
                    Circle()
                        .fill(isSelected ? AppColor.primary : Color.clear)
                        .frame(width: 10, height: 10)
                )
        }
    }
}

struct SnackbarModifier: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        ZStack(alignment: .bottom) {
            content

            if let message = message {
                Text(message)
                    .font(.bodyMedium)
                    .foregroundColor(AppColor.onPrimary)
                    .padding()
                    .background(AppColor.inverseSurface)
                    .cornerRadius(8)
                    .padding()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut, value: message)
        .task(id: message) {
            guard message != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation {
                message = nil
            }
        }
    }
}

extension View {
    func snackbar(message: Binding<String?>) -> some View {
        modifier(SnackbarModifier(message: message))
    }
}

struct TeamQuantityItem: View {
    let quantity: TeamQuantity
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        VStack {
            Text("\(quantity.rawValue)")
                .font(.bodyMedium)
                .foregroundColor(isSelected ? AppColor.primary : AppColor.outline)

            RadioButton(isSelected: isSelected, action: onSelect)
        }
    }
}
