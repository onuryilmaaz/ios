import SwiftUI

/// Ülke → il/eyalet → ilçe/şehir seçimi. RN: screens/user/LocationSelectionScreen.tsx
/// Türkiye dışı ülkeler Diyanet'in yurtdışı listesinden; tek eyaletli ülkede eyalet adımı atlanır.
struct LocationSelectionView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var countryId: String = Locations.selectedCountryId
  @State private var stateId: String? = Locations.selectedStateId
  @State private var districtId: String? = LocalStore.string(Locations.districtIdKey)
  @State private var step: Step = Locations.selectedStateId == nil ? .state : .district
  @State private var query = ""

  private enum Step { case country, state, district }

  var body: some View {
    let teal = tokens.accentFill
    let selectedState = stateId.flatMap { Locations.state($0) }
    let selectedDistrict = districtId.flatMap(Locations.district)
    let foldedQuery = Locations.foldKey(query)

    VStack(spacing: 0) {
      StandardHeader(title: t("location.title"))
      ScrollView {
        LazyVStack(spacing: 7) {
          HStack {
            Button(action: back) {
              HStack(spacing: 3.5) {
                Ionicon(dirIcon("chevron-back"), size: 24, color: teal)
                Text(headerTitle(selectedState))
                  .font(.system(size: 14, weight: .bold))
                  .foregroundStyle(tokens.inkStrong)
              }
            }
            .buttonStyle(PressableStyle())
            Spacer()
            if step == .district, let selectedDistrict {
              Text(selectedDistrict.name)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(tokens.accentText)
                .padding(.horizontal, 10.5)
                .padding(.vertical, 3.5)
                .background(tokens.pick(Accent.s500.opacity(0.15), Accent.s50, styled: tokens.accentSoft), in: .capsule)
            } else if step == .state {
              // Ülke değiştir: Türkiye dışı vakitler de buradan seçilir.
              Button {
                Haptics.impact(.light)
                query = ""
                step = .country
              } label: {
                HStack(spacing: 3.5) {
                  Ionicon("globe-outline", size: 14, color: tokens.accentText)
                  Text(Locations.country(countryId)?.displayName ?? "")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(tokens.accentText)
                }
                .padding(.horizontal, 10.5)
                .padding(.vertical, 3.5)
                .background(tokens.pick(Accent.s500.opacity(0.15), Accent.s50, styled: tokens.accentSoft), in: .capsule)
              }
              .buttonStyle(PressableStyle())
              .accessibilityLabel(t("location.changeCountry"))
            }
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 10.5)
          .background(tokens.surface, in: .rect(cornerRadius: 21))
          .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
          .padding(.vertical, 8)

          switch step {
          case .country:
            searchField
            let list = Locations.countries.filter(matches)
            if list.isEmpty { empty(t("location.noResults")) }
            ForEach(list, id: \.id) { country in
              item(country.displayName, selected: countryId == country.id, showChevron: true) {
                choose(country: country.id)
              }
            }
          case .state:
            searchField
            let states = Locations.states(ofCountry: countryId)
            let regions = states.filter {
              foldedQuery.isEmpty || [$0.name, $0.name_en].contains { Locations.foldKey($0).contains(foldedQuery) }
            }
            let cities = foldedQuery.isEmpty ? [] : states.flatMap { region in
              Locations.districts(ofState: region._id).filter { Locations.districtMatches($0, foldedQuery: foldedQuery) }
            }
            if regions.isEmpty && cities.isEmpty { empty(t("location.noResults")) }
            ForEach(regions, id: \._id) { state in
              item(state.name, selected: stateId == state._id, showChevron: true) {
                stateId = state._id
                districtId = nil
                query = ""
                step = .district
              }
            }
            ForEach(cities, id: \._id) { district in
              districtItem(district, region: Locations.state(district.state_id)?.name)
            }
          case .district:
            if let stateId {
              searchField
              let districts = Locations.districts(ofState: stateId).filter {
                foldedQuery.isEmpty || Locations.districtMatches($0, foldedQuery: foldedQuery)
              }
              if districts.isEmpty {
                empty(t(foldedQuery.isEmpty ? "location.noDistricts" : "location.noResults"))
              }
              ForEach(districts, id: \._id) { district in
                districtItem(district)
              }
            }
          }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 24)
      }
      .scrollIndicators(.hidden)
      .scrollDismissesKeyboard(.interactively)
      // Adım değişince liste en üstten başlar: il listesinde aşağıdaki bir ile (ör. Edirne) dokununca
      // kısa ilçe listesi eski kaydırma konumunun üstünde kalıp boş görünüyordu.
      .id(step)
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
  }

  private func headerTitle(_ selectedState: Locations.State?) -> String {
    switch step {
    case .country: t("location.chooseCountry")
    case .state: countryId == Locations.turkeyId ? t("location.chooseState") : t("location.chooseRegion")
    case .district: selectedState?.name ?? ""
    }
  }

  private var searchField: some View {
    HStack(spacing: 7) {
      Ionicon("search", size: 16, color: tokens.textSecondary)
      TextField(t(step == .country ? "location.searchCountry" : "location.searchDistrict"), text: $query)
        .font(.system(size: 15))
        .foregroundStyle(tokens.textPrimary)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .submitLabel(.search)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 11)
    .background(tokens.surface, in: .rect(cornerRadius: 10.5))
    .overlay(RoundedRectangle(cornerRadius: 10.5).stroke(tokens.line, lineWidth: 1))
  }

  private func matches(_ c: Locations.Country) -> Bool {
    let q = Locations.foldKey(query)
    return q.isEmpty || Locations.foldKey(c.displayName).contains(q) || Locations.foldKey(c.name).contains(q)
  }

  /// Ülke seçildi: tek eyaleti varsa doğrudan şehirlere geçilir.
  private func choose(country id: String) {
    let states = Locations.states(ofCountry: id)
    if id != countryId {
      stateId = nil
      districtId = nil
    }
    countryId = id
    query = ""
    if states.count == 1, let only = states.first {
      stateId = only._id
      step = .district
    } else {
      step = .state
    }
  }

  private func back() {
    query = ""
    switch step {
    case .district:
      districtId = nil
      // Tek eyaletli ülkede eyalet listesi yok: doğrudan ülkelere dön.
      step = Locations.states(ofCountry: countryId).count == 1 ? .country : .state
    case .state:
      step = .country
    case .country:
      dismiss()
    }
  }

  private func empty(_ text: String) -> some View {
    return VStack(spacing: 6) {
      SceneAnimation(scene: "location").frame(width: 140, height: 140)
      Text(text).foregroundStyle(tokens.pick(Forest.s300, Forest.s500, styled: tokens.inkMuted)).multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(28)
    .background(tokens.fieldFill, in: .rect(cornerRadius: 10.5))
    .overlay(RoundedRectangle(cornerRadius: 10.5).stroke(tokens.line, lineWidth: 1))
  }

  private func districtItem(_ district: Locations.District, region: String? = nil) -> some View {
    item(district.name, selected: districtId == district._id, showChevron: false,
         note: region.map(Locations.displayName)) {
      Locations.select(stateId: district.state_id, districtId: district._id, source: "manual")
      dismiss()
    }
  }

  private func item(_ name: String, selected: Bool, showChevron: Bool, note: String? = nil, action: @escaping () -> Void) -> some View {
    let dark = tokens.isDark
    let teal = tokens.accentFill
    return Button {
      Haptics.impact(.light)
      action()
    } label: {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(name)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(selected ? tokens.accentText : tokens.inkStrong)
          if let note {
            Text(note).font(.footnote).foregroundStyle(tokens.textSecondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if selected {
          Ionicon("checkmark-circle", size: 24, color: teal)
        } else if showChevron {
          Ionicon(dirIcon("chevron-forward"), size: 24, color: dark ? Color(hex: 0x4b5563) : Forest.s400)
        }
      }
      .padding(14)
      .background(selected ? (tokens.accentTint) : tokens.surface, in: .rect(cornerRadius: 10.5))
      .overlay(RoundedRectangle(cornerRadius: 10.5).stroke(selected ? (tokens.accentFill) : tokens.line, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
  }
}
