import SwiftUI

/// Attendee second page: everyone by zone, the own zone first, the own name marked "(You)".
struct FriendsView: View {
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        ScrollView {
            ZoneDirectoryView(
                store: coordinator.checkIns, ownName: coordinator.userName,
                preferredZoneID: coordinator.ownCheckIn?.zoneID
            )
            .padding()
        }
    }
}
