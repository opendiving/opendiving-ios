import OpenDivingKit
import SwiftUI

/// The listings a contact picker or the contact form's name field offers, each marked as a
/// listing rather than one of the diver's contacts, with OpenStreetMap's credit at their foot.
struct ListingRows: View {
  let listings: [ContactListing]
  let take: (ContactListing) -> Void

  var body: some View {
    Section {
      ForEach(listings) { listing in
        Button {
          take(listing)
        } label: {
          ListingRowLabel(listing: listing)
        }
      }
    } footer: {
      AttributionLine(credits: credits)
    }
  }

  /// Each source's credit once, in the order the listings name them.
  private var credits: [String] {
    var seen: Set<String> = []
    return listings.map(\.attribution).filter { seen.insert($0).inserted }
  }
}

/// One listing: its name, the mark that says it is a listing, and its town and country.
struct ListingRowLabel: View {
  let listing: ContactListing

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Text(listing.name).foregroundStyle(Color.primary)
        BadgeView(ContactListing.mark, style: .outline)
      }
      if let subtitle = listing.subtitle {
        Text(subtitle).font(.subheadline).foregroundStyle(Color.secondary)
      }
    }
  }
}

#Preview {
  List {
    ListingRows(
      listings: [
        ContactListing(
          name: "Example Divers", roles: ["dive_center"],
          address: ContactAddressRead(city: "Dahab", country: "Egypt"), latitude: 28.5,
          longitude: 34.51,
          externalIds: [ExternalIdRead(registry: "openstreetmap", identifier: "node/1")],
          attribution: "[© OpenStreetMap contributors](https://osm.org/copyright)")
      ], take: { _ in })
  }
}
