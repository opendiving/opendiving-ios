import Foundation
import OpenDivingKit
import Testing

/// A form's trip map fits its places as the web's `LocationsMap` does.
struct MapCameraTests {
  private static let fiji = MapPoint(name: "Fiji", latitude: -17.8, longitude: 178)
  private static let samoa = MapPoint(name: "Samoa", latitude: -13.8, longitude: -172)
  private static let tonga = MapPoint(name: "Tonga", latitude: -21.1, longitude: -175.2)
  /// Photon's box for the country, which runs the whole way round.
  private static let fijiCountry = MapPoint(
    name: "Fiji", latitude: -17, longitude: 179,
    bounds: LatLonBounds(south: -22, north: -12, west: -180, east: 180))

  /// The degrees of longitude a frame `width` points wide shows at `zoom`.
  private func degreesAcross(_ width: Double, at zoom: Double) -> Double {
    width / (512 * pow(2, zoom)) * 360
  }

  @Test func theWebsNumbers() {
    #expect(MapCamera.placedZoom == 11)
    #expect(MapCamera.maxZoom == 17)
    #expect(MapCamera.minZoom == 0)
    #expect(MapCamera.world == MapCamera(latitude: 20, longitude: 0, zoom: 0))
  }

  @Test func nothingPlacedOrNoFrameIsTheWorld() {
    #expect(MapCamera.fit([], width: 360, height: 200) == .world)
    #expect(MapCamera.fit([Self.fiji], width: 0, height: 0) == .world)
  }

  @Test func aLonePlaceOpensNoDeeperThanAPageHeadsMap() {
    let camera = MapCamera.fit([Self.fiji], width: 360, height: 200)
    #expect(camera.zoom == 9)
    #expect(abs(camera.latitude - Self.fiji.latitude) < 1e-9)
    #expect(abs(camera.longitude - Self.fiji.longitude) < 1e-9)
  }

  @Test func placesAcrossTheAntimeridianFitTheShortWayRound() {
    let camera = MapCamera.fit([Self.fiji, Self.samoa, Self.tonga], width: 360, height: 200)
    #expect(abs(camera.longitude - -177) < 1e-9)
    // Ten degrees apart, which the long way round would make 350.
    #expect(degreesAcross(360 - 48, at: camera.zoom) >= 10)
    #expect(degreesAcross(360 - 48, at: camera.zoom) < 30)
  }

  @Test func aPlaceWithAFootprintFitsTheFootprint() {
    let egypt = MapPoint(
      name: "Egypt", latitude: 26.8, longitude: 30.8,
      bounds: LatLonBounds(south: 22, north: 31.7, west: 24.7, east: 36.9))
    let camera = MapCamera.fit([egypt], width: 360, height: 200)
    #expect(camera.zoom < 5)
    #expect(degreesAcross(360 - 48, at: camera.zoom) >= 36.9 - 24.7)
    #expect(abs(camera.longitude - 30.8) < 1e-9)
  }

  @Test func aFootprintAcrossTheAntimeridianStaysOneInterval() {
    let fiji = MapPoint(
      name: "Fiji", latitude: -17.8, longitude: 178,
      bounds: LatLonBounds(south: -21, north: -12, west: 176, east: -178))
    let camera = MapCamera.fit([fiji], width: 360, height: 200)
    #expect(abs(camera.longitude - 179) < 1e-9)
  }

  @Test func aBoxThatCirclesTheWorldFitsAroundItsOwnPoint() {
    let camera = MapCamera.fit([Self.fijiCountry], width: 360, height: 200)
    #expect(abs(camera.longitude - 179) < 1e-9)
    #expect(degreesAcross(360 - 48, at: camera.zoom) >= 10)
    #expect(degreesAcross(360 - 48, at: camera.zoom) < 30)
  }

  @Test func aBoxThatCirclesTheWorldLeavesAnotherPlaceItsOwnFit() {
    let apia = MapPoint(name: "Apia", latitude: -13.8, longitude: -171.8)
    for points in [[Self.fijiCountry, apia], [apia, Self.fijiCountry]] {
      let camera = MapCamera.fit(points, width: 360, height: 200)
      // From 174 to Apia's 188.2, the short way round.
      #expect(abs(camera.longitude - -178.9) < 1e-9)
      #expect(degreesAcross(360 - 48, at: camera.zoom) >= 14.2)
      #expect(degreesAcross(360 - 48, at: camera.zoom) < 30)
    }
  }

  @Test func newZealandsUnwrappedBoxFitsAroundItsOwnPoint() {
    let newZealand = MapPoint(
      name: "New Zealand", latitude: -41.8, longitude: 172.8,
      bounds: LatLonBounds(south: -52.8, north: -29.2, west: -179.059, east: 179.364))
    let camera = MapCamera.fit([newZealand], width: 360, height: 200)
    #expect(abs(camera.longitude - 172.8) < 1e-9)
    #expect(degreesAcross(360 - 48, at: camera.zoom) < 90)
  }

  @Test func theWholeWorldFitsAtTheShallowestZoom() {
    let world = MapPoint(
      name: "Everywhere", latitude: 0, longitude: 0,
      bounds: LatLonBounds(south: -85, north: 85, west: -180, east: 180))
    #expect(MapCamera.fit([world], width: 360, height: 200).zoom == 0)
  }

  @Test func aFrameNoWiderThanItsPaddingStillAnswers() {
    let camera = MapCamera.fit([Self.fiji], width: 48, height: 48)
    #expect(camera.zoom.isFinite)
  }

  @Test func theBoundsAreWhatTheFrameShows() {
    let camera = MapCamera(latitude: 28.5, longitude: 34.5, zoom: 10)
    let bounds = camera.bounds(width: 390, height: 400)
    #expect(abs(bounds.west - (34.5 - degreesAcross(195, at: 10))) < 1e-9)
    #expect(abs(bounds.east - (34.5 + degreesAcross(195, at: 10))) < 1e-9)
    #expect(bounds.south < 28.5 && bounds.north > 28.5)
    // Mercator stretches the north half, so it holds fewer degrees than the south.
    #expect(bounds.north - 28.5 < 28.5 - bounds.south)
    let fitted = MapCamera.fit([Self.fiji, Self.samoa, Self.tonga], width: 360, height: 200)
    let shown = fitted.bounds(width: 360, height: 200)
    for point in [Self.fiji, Self.tonga] {
      #expect(shown.south < point.latitude && point.latitude < shown.north)
    }
  }

  /// The world stays taller than the map, so a map zoomed all the way out still pans vertically.
  @Test func theFurthestZoomKeepsTheWorldTallerThanTheMap() {
    let zoom = MapCamera.furthestZoom(height: 874)
    let world = 512 * pow(2, zoom)
    #expect(abs(world / 874 - pow(2, MapCamera.verticalSlack)) < 1e-9)
    #expect(world > 874)
    // A map short enough that the whole world at zoom 0 already overfills it, and no map yet.
    #expect(MapCamera.furthestZoom(height: 200) == MapCamera.minZoom)
    #expect(MapCamera.furthestZoom(height: 0) == MapCamera.minZoom)
  }

  /// Half the map's height of world stays above and below the camera's point.
  @Test func aHeldLatitudeZoomsOutOnlyWhileTheWorldCoversHalfTheMapEachSide() {
    #expect(MapCamera.zoomHolding(latitude: 0, height: 512) == 0)
    #expect(abs(MapCamera.zoomHolding(latitude: 0, height: 1024) - 1) < 1e-9)
    // Away from the equator the nearer pole decides, north or south alike: the furthest zoom out
    // shows the world's edge at the map's.
    let north = MapCamera.zoomHolding(latitude: 28.5, height: 874)
    #expect(north > MapCamera.zoomHolding(latitude: 0, height: 874))
    #expect(abs(north - MapCamera.zoomHolding(latitude: -28.5, height: 874)) < 1e-9)
    let shown = MapCamera(latitude: 28.5, longitude: 0, zoom: north).bounds(width: 390, height: 874)
    #expect(abs(shown.north - 85.0511287798066) < 1e-6)
    #expect(shown.south > -85)
    // A map shorter than a world at the furthest zoom, and the pole, are clamped.
    #expect(MapCamera.zoomHolding(latitude: 0, height: 20) == MapCamera.minZoom)
    #expect(MapCamera.zoomHolding(latitude: 90, height: 800) == MapCamera.maxZoom)
  }

  /// What showed above a panel still shows from top to bottom once the panel lowers, across a
  /// taller frame, and the panel raised again returns the zoom it set off from.
  @Test func aTallerFrameZoomsInOnTheSameStretchFromNorthToSouth() {
    let half = MapCamera(latitude: 28.49, longitude: 34.51, zoom: 13)
    let lowered = MapCamera(
      latitude: half.latitude, longitude: half.longitude,
      zoom: MapCamera.zoom(half.zoom, keepingSpanFrom: 358, to: 689))
    let before = half.bounds(width: 393, height: 358)
    let after = lowered.bounds(width: 393, height: 689)
    #expect(abs(after.north - before.north) < 1e-9)
    #expect(abs(after.south - before.south) < 1e-9)
    #expect(after.east - after.west < before.east - before.west)
    #expect(abs(MapCamera.zoom(lowered.zoom, keepingSpanFrom: 689, to: 358) - half.zoom) < 1e-9)
    // No frame to measure leaves the zoom where it was.
    #expect(MapCamera.zoom(13, keepingSpanFrom: 0, to: 689) == 13)
  }

  @Test func theWorldsBoundsStopWhereMercatorIsCut() {
    let bounds = MapCamera.world.bounds(width: 390, height: 2000)
    #expect(abs(bounds.north - 85.0511287798066) < 1e-9)
    #expect(abs(bounds.south + 85.0511287798066) < 1e-9)
    #expect(bounds.east - bounds.west > 270)
  }
}
