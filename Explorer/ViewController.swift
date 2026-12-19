//
//  ViewController.swift
//  Explorer
//
//  Created by Home on 7/16/18
//  Copyright © 2018 Home. All rights reserved.
//
//  /Users/g.r.akhtar/_NEW_/_Final_/Explorer/Explorer/ViewController.swift
//

import AVKit
import UIKit
import GoogleMaps
import CoreLocation
import UserNotifications
import AudioToolbox
import Foundation
import Darwin

let STEP     = 35.0  // meters
let ACCURACY = STEP/2.0  // meters
let TURNGLE  = 18.0  // degrees
let MOVING_SPEED: CLLocationSpeed = 0.5  // m/s; below it the course is not trusted
let MAP_TURN: CLLocationDegrees = 5.0  // a compass change this large turns the map between positions
let UPDATE_VIEW = 3
let HEADING_FILTER: CLLocationDegrees = 3.0
let MIN_DISTANCE: CLLocationDistance = 10.0
let OUTAGE   = 10

extension UIColor {
    static let oceanBlue = UIColor(red: 0.3, green: 0.66, blue: 0.85, alpha: 1.0)
}

class ViewController: UIViewController, CLLocationManagerDelegate, GMSMapViewDelegate {
    var locationManager: CLLocationManager!
    var mapView: GMSMapView!
//    var markers: [GMSMarker] = []
    var markerMap: [UInt: GMSMarker] = [:]
    var userPreference = UserPreference.shared
    var park: CLLocation = CLLocation.zero1
    var lock: CLLocation = CLLocation.zero1
    var firstCall: Bool = true // One-time check to send first packet to ground
    var lox: [CLLResponse]? // ground data location array
    // Zero means nobody has signed in. It used to be 3, which the server calls
    // iPhoneXI - so an unsigned handset wrote its walk into another device's
    // track, and whichever row arrived second was dropped by the unique key on
    // (user_id, rec_at) with nothing said. Naming nobody is refused by the
    // server, which is the honest outcome; the readings wait in the buffer.
    var tid: UInt = 0 // tracking id
    var eye: UInt = 0 // My marker index
    var locations = [CLLocation]() // current location set
    var lockCount: Int = 0
    var p1 = CLLocation.zero1.coordinate // tracking user last location
    var heading1: CLHeading?
    var headingOffset: CLLocationDegrees = 0  // walking direction minus where the phone points, at the last course
    var trueHeadingNow: CLLocationDegrees = -1  // the compass's latest reading
    var mapHeading: CLLocationDegrees = -1  // the bearing the map was last turned to
    var deltaHeadings = [Double]()
    let points = GMSMutablePath()
    var polyline: GMSPolyline?
    var inProgress: Bool = false
    var Hop: Double = MIN_DISTANCE
    var hop: Double = MIN_DISTANCE
    
    var timer: DispatchSourceTimer?
    var moveAve = MovingAverage(windowSize: 10)
    let center = UNUserNotificationCenter.current()
    let lsManager = LocationSyncManager()
    let globalAudioEngine = FadingAudioEngine()

    var player: AVAudioPlayer!
    var isOnline: Bool {
        return NetStatus.tell.isConnected
    }
    let locationQueue = DispatchQueue(label: "com.home.explorer.locationQueue")
    let locDespQueue = DispatchQueue(label: "com.home.explorer.locDespQueue", qos: .background)

    private var cachedLid: [String: UInt] = [:]
    var lid: [String: UInt] { cachedLid }

    private func updateCachedLid() {
        let list = self.lox ?? []
        cachedLid = Dictionary(uniqueKeysWithValues: list.map { (String($0.id), $0.uid) })
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        NetMonitor()
        configureLocationManager()

        // Identity comes from the account the server confirmed, not from the
        // constant below it. eye stays only as the value used before anyone
        // has signed in.
        if DeviceSession.isIdentified { eye = UInt(DeviceSession.pid) }

        // The opening position is the last one this device saved, falling back
        // to zero point. It used to be looked up in a compiled-in table whose
        // every entry held that same zero point anyway, so nothing is lost by
        // asking the table nothing at all.
        park = CLLocation(latitude: p1.latitude, longitude: p1.longitude)
        if let p2 = UserPreference.shared.loadCoordinate() {
            park = p2
        }

        tid  = eye
        lock = park
        initializeMapView()
        sendCLLocations(ls: CLLRelayAndRequest(pid: UInt32(eye), loc: []), completion: { result in
            if result { self.makeMarkers() }
        })
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in }

        setupTimer()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        // Without a token this build is on the branch setCLLocationi.php is
        // about to delete. It would not crash when that lands - it would post,
        // be refused, receive an empty list and look like a walk nobody took.
        if !DeviceSession.isIdentified && !askedToSignIn {
            askedToSignIn = true
            promptForSignIn()
        }
    }

    var askedToSignIn = false

    func promptForSignIn(message: String? = nil) {
        let alert = UIAlertController(
            title: "Sign in",
            message: message ?? "This device posts as whoever signs in here. Until it does, the server cannot tell it apart from any other.",
            preferredStyle: .alert)

        alert.addTextField { $0.placeholder = "Name"; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
        alert.addTextField { $0.placeholder = "Password"; $0.isSecureTextEntry = true }

        alert.addAction(UIAlertAction(title: "Sign in", style: .default) { [weak self] _ in
            let name = (alert.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let pass = alert.textFields?.last?.text ?? ""
            guard !name.isEmpty, !pass.isEmpty else {
                self?.promptForSignIn(message: "Both a name and a password are needed.")
                return
            }
            DeviceSession.signIn(name: name, password: pass, urlPath: UserPreference.url) { result in
                switch result {
                case .success(let pid):
                    self?.eye = UInt(pid)
                    self?.tid = UInt(pid)
                    self?.makeMarkers()
                case .failure(let why):
                    self?.promptForSignIn(message: why.readable)
                }
            }
        })

        // Refusing is allowed: the endpoint still accepts an untokened post
        // today, so the walk is still recorded. It stops being allowed at
        // stage two, which is why the ask comes back on the next launch.
        alert.addAction(UIAlertAction(title: "Not now", style: .cancel))
        present(alert, animated: true)
    }
    
    func setupTimer() {
      //Timer.scheduledTimer(timeInterval: 5, target: self, selector: #selector(main), userInfo: nil, repeats: true)

        timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .background))
        timer?.schedule(wallDeadline: .now(), repeating: .seconds(UPDATE_VIEW))
        timer?.setEventHandler { [weak self] in
            self?.tick()
        }
        timer?.resume()
    }

    @objc func tick() {
        guard !self.inProgress else {return}
        self.inProgress = true
        defer { self.inProgress = false }

        locDespQueue.async { [self] in
            
            redrawLine()
            
            if isOnline {
                if !locations.isEmpty {
                    sendDataToUrl()
                }
            }
            else {
                if locations.count > OUTAGE {
                    self.lsManager.bufferIfOffline(self.locations)
                    locationQueue.async { self.locations.removeAll() }
                }
            }
          
            let backlog = lsManager.countLocations
            if  backlog > 0 {
                lsManager.flushBufferIfOnline(eye, tid: lid) // as far as location list has fewer than sql points
            }
            
            DispatchQueue.main.async {
                self.updateMarkers()
                self.userPreference.saveCoordinate(self.park.coordinate)
            }
        }
    }
    
    func initializeMapView() {
        // GMSMapViewOptions belongs to a much later SDK. GoogleMaps 10.x needs
        // iOS 15 and can never reach a 5s, so this project stays on 3.8.0 and
        // builds the map from a camera, which is the same thing spelled older.
        let camera = GMSCameraPosition.camera(withTarget: park.coordinate, zoom: 15)
        mapView = GMSMapView.map(withFrame: .zero, camera: camera)
        mapView.mapType = GMSMapViewType.normal
        mapView.delegate = self

        mapView.isMyLocationEnabled = true
        mapView.settings.compassButton = true
        mapView.settings.myLocationButton = true

        // Instead of replacing self.view, add as a subview
        mapView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(mapView)
        
        polyline = GMSPolyline(path: points)
        polyline?.strokeWidth = 4.0
        polyline?.strokeColor = UIColor.oceanBlue
        polyline?.geodesic = true
        polyline?.map = mapView
        
        // Pin mapView to the edges (or adjust as needed for other subviews)
        NSLayoutConstraint.activate([
            mapView.topAnchor.constraint(equalTo: self.view.topAnchor),
            mapView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            mapView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor)
        ])
    }
    
    func mapView(_ mapView: GMSMapView, didLongPressInfoWindowOf marker: GMSMarker) {
        if tid != eye { // find current id's marker, restore its color & lower zIndex
            if let marker1 = markerMap[tid] {
                // = markers.first(where: { $0.userData as! UInt == self.tid }) {
                marker1.icon = GMSMarker.markerImage(with: UserPreference.colors[Int(tid) % 10])
                marker1.zIndex = 1
            }
        }
        
        tid = marker.userData as! UInt // new id to track
        if let marker1 = markerMap[tid] {
            // = markers.first(where: { $0.userData as! UInt == self.tid }) {
            if tid != eye { marker1.icon = GMSMarker.markerImage(with: .cyan) }
            marker1.zIndex = 2
            p1 = marker.position
            if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                cautionWarning(title: String("🌅 Morning Walk\nVersion \(version)"),
                               message: String("\(marker.title!)")
                               + String(format: "@(%.5f, %.5f)", p1.latitude, p1.longitude)
                               + String("\r\n\(UserPreference.url)")
                               + String("\r\nspeed(kph): \(lsManager.countLocations)")
                );
            }
        }
    }
    
    func configureLocationManager() {
        let manager = CLLocationManager()
        locationManager = manager
        manager.delegate = self
        
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = STEP // Customize as needed
        
        manager.headingFilter = HEADING_FILTER
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        
        // authorizationStatus moved onto the manager in iOS 14; on 12 it is
        // still the class method.
        let status: CLAuthorizationStatus
        if #available(iOS 14.0, *) { status = manager.authorizationStatus }
        else { status = CLLocationManager.authorizationStatus() }

        // Request authorization safely
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            print("Location access denied or restricted")
        default:
            break
        }
        
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let clError = CLError(_nsError: error as NSError)
        switch clError.code {
        case .denied:
            print("Location access denied by user.")
            manager.stopUpdatingLocation()
        case .locationUnknown:
            print("Location temporarily unavailable.")
        default:
            print("Location error: \(clError.localizedDescription)")
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        // At each position the walking direction (GPS course) turns the map, and how far the phone
        // points away from it is kept, so the compass can turn the map until the next position.
        if loc.course >= 0 && loc.speed >= MOVING_SPEED {
            if trueHeadingNow >= 0 { headingOffset = angleBetween(loc.course, trueHeadingNow) }
            turnMap(to: loc.course)
        }
        guard -1 < loc.horizontalAccuracy && loc.horizontalAccuracy <= ACCURACY else { return }
        if loc.speed > 0.01 && loc !=  park {
            hop += loc.distance(from: lock)
            if  hop >= Hop {
                hop -= Hop
                stampData(loc)
            }
            Hop = updateHOP(loc)
            lock = loc
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
        if heading1 == nil {heading1 = heading}
        else {
            var delta = heading.trueHeading - heading1!.trueHeading
            
            if delta > 180 { delta -= 360.0 }
            else if delta <= -180 { delta += 360.0 }
            deltaHeadings.append(delta)
            if deltaHeadings.count > 4 {
                if abs(deltaHeadings.reduce(0, +)) > Double(deltaHeadings.count/2)*HEADING_FILTER {
                    stampData(lock)
                }
                deltaHeadings.removeFirst()
            }
            heading1 = heading
        }
        
        // Between positions the compass turns the map, corrected to the walking direction,
        // whenever that bearing has moved MAP_TURN degrees.
        trueHeadingNow = heading.trueHeading
        let bearing = heading.trueHeading + headingOffset
        if heading.trueHeading >= 0 && (mapHeading < 0 || abs(angleBetween(bearing, mapHeading)) >= MAP_TURN) {
            turnMap(to: bearing)
        }
    }
    
    // The signed difference a - b, folded into -180...180 degrees.
    func angleBetween(_ a: CLLocationDegrees, _ b: CLLocationDegrees) -> CLLocationDegrees {
        var d = (a - b).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 } else if d <= -180 { d += 360 }
        return d
    }

    func turnMap(to bearing: CLLocationDegrees) {
        var b = bearing.truncatingRemainder(dividingBy: 360)
        if b < 0 { b += 360 }
        mapHeading = b
        mapView.animate(toBearing: b)
    }

    func stampData(_ loc: CLLocation) {
        if loc.speed > 0.01 && loc != park {
            Hop = 0
            locationQueue.async {
                self.locations.append(loc)
                self.points.add(loc.coordinate)
            }
            park = loc
        }
    }
    
    func updateHOP(_ loc: CLLocation) -> Double {
        if(loc.speed >= 0 && loc.speedAccuracy > 0) {
            let kph = (loc.speed * 3.6).rounded()
            if((0.5..<150).contains(kph)) {
                let x = moveAve.add(kph) / 2
                return 5 * (x + 7)
            }
        }
        
        return Hop
    }
    
    func redrawLine() {
        guard points.count() > 2 else { return }
        
        while points.count() > 256 {
            points.removeCoordinate(at: 0)
        }
        
        polyline?.path = points
    }
/*
    func createMarkers() {
        guard let userLocations = self.lox else { return }
        
        self.markers = userLocations.map { user in
        //  self.markers = UserPreference.users.map { user in
            let marker = GMSMarker(position: user.coordinate)
            marker.title = user.name
            marker.userData = user.id
            marker.rotation = Double.random(in: -5...5)
            marker.zIndex = (user.id == self.eye) ? 2 : 1
            
            let colorIndex = Int(truncatingIfNeeded: user.id) % UserPreference.colors.count
            marker.icon = GMSMarker.markerImage(with: UserPreference.colors[colorIndex])
            marker.map = mapView
            
            return marker
        }
    }
    
    func updateMarkers() {
        guard let userLocations = self.lox else { return }
        
        // Build a safe lookup dictionary for markers by id
        let markerMap = markers.reduce(into: [UInt: GMSMarker,]()) { result, marker in
            if let id = marker.userData as? UInt {
                result[id] = marker // safely overwrites duplicates
            }
        }
        
        // Update marker positions
        for lox in userLocations {
            if let marker = markerMap[lox.id] {
                marker.position = lox.coordinate // it converts coe to CLLocationCorrdinate
            }
        }
        
        if !isOnline { // Animate camera based on online status
            mapView.animate(toLocation: lock.coordinate)
        } else if let user = userLocations.first(where: { $0.id == tid }) {
            mapView.animate(toLocation: user.coordinate)
        }
    }
*/
    // Names arrive only on the answer to an empty lox - getCLLocationsFor asks
    // for them, updateCLLocationsFor does not - so they are kept as they pass.
    var peerNames: [UInt: String] = [:]

    func nameFor(_ user: CLLResponse) -> String {
        if let n = user.name, !n.isEmpty { peerNames[user.id] = n; return n }
        return peerNames[user.id] ?? "#\(user.id)"
    }

    // One marker per peer, made on demand. Colour follows the user_id rather
    // than a position in a list, so it stays with a person as the roll changes
    // and cannot index past the end of the table.
    @discardableResult
    func markerFor(_ user: CLLResponse) -> GMSMarker {
        if let existing = markerMap[user.id] {
            existing.title = nameFor(user)
            return existing
        }
        let marker = GMSMarker(position: user.coordinate)
        marker.title = nameFor(user)
        marker.userData = user.id
        marker.icon = GMSMarker.markerImage(
            with: UserPreference.colors[Int(user.id) % UserPreference.colors.count])
        marker.rotation = Double.random(in: -5...5)
        marker.map = mapView

        if user.id == eye {
            marker.position = park.coordinate
            marker.zIndex = 2
        }
        markerMap[user.id] = marker
        return marker
    }

    // The roll comes from the server. It used to come from a list compiled into
    // the app, which disagreed with the server about who ids 3, 4 and 5 were,
    // and which could not show anybody it had never heard of - so a peer the
    // server knew about simply never appeared on the map.
    func makeMarkers() {
        guard let userLocations = self.lox else { return }
        for user in userLocations { markerFor(user) }
    }
    
    func updateMarkers() {
        guard let userLocations = self.lox else { return }
        for lox in userLocations {
            // Make one for anybody newly visible, rather than skipping them.
            let marker = markerFor(lox)
            marker.position = lox.coordinate
        }
        
        if !self.isOnline { // Animate camera based on online status
            self.mapView.animate(toLocation: self.lock.coordinate)
        } else if let user = userLocations.first(where: { $0.id == self.tid }) {
            self.mapView.animate(toLocation: user.coordinate)
        }
    }
    
    func sendDataToUrl() {
        lockCount = locations.count
        let lock = CLLRelayAndRequest(
            pid: UInt32(tid),
            loc: locations, // Array(locations.prefix(10)), // only select first 10 locations
            tid: lid)
        sendCLLocations(ls: lock) { result in
            // An unauthorised post is answered with 200 and an empty list,
            // which decodes as cleanly as a real answer - so "it parsed" is not
            // "it was stored", and clearing on that alone throws the walk away.
            // Only a device the server can name may drop what it has sent.
            if result && DeviceSession.isIdentified { // Mutate locations safely on the dedicated queue
                self.locationQueue.async {
                    if self.lockCount < self.locations.count {
                        if self.lockCount > 0 { self.locations.removeFirst(self.lockCount) }
                    } else { self.locations.removeAll() }
                }
            }
        }
    }
    
    func sendCLLocations(ls: CLLRelayAndRequest, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: UserPreference.url + "/setCLLocationi.php") else { return completion(false) }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpMethod = "POST"
        
        let jsonEncoder = JSONEncoder()
        //jsonEncoder.outputFormatting = .prettyPrinted
        //print(jsonEncoder.userInfo)
        do {
            let encodedLocations = try jsonEncoder.encode(ls)
            request.httpBody = encodedLocations
            
            //let endcodeStringLocations = String(data: encodedLocations, encoding: .utf8)!
            //print(endcodeStringLocations)
            //print("\(ls.lox.count)")
        } catch {
            //print("Encoding error: \(error.localizedDescription)")
            return completion(false)
        }

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return completion(false) }
            
            if let error = error { return completion(false) }
            guard let data = data else { return completion(false) }
            //print("Server response:", String(data: data, encoding: .utf8) ?? "nil")

            do {
                let decoder = JSONDecoder()
                let decodedLocations = try decoder.decode([CLLResponse].self, from: data)
                
                DispatchQueue.main.async {
                    if !decodedLocations.isEmpty {
                        self.lox = decodedLocations
                        self.updateCachedLid()
                        //print("lox received: \(self.lox!.count)")
                        if self.firstCall {
                            self.firstCall = false
                            self.welcomeToMorningWalk()
                        }
                        return completion(true)
                    } else {
                        //print("Empty Response, No locations received from server.")
                        return completion(false)
                    }
                }
            } catch {
                //print("Decoding error: \(error.localizedDescription)")
                return completion(false)
            }
        }.resume()
    }

    func welcomeToMorningWalk() {
        playTune()
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            cautionWarning(title: String("🌅 Morning Walk\nVersion \(version)"),
                           message: String("© Copyright 2018-26, PQR & Co\nAll rights reserved."));
        }
    }
    
    func cautionWarning(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: UIAlertController.Style.alert)
        alert.addAction(UIAlertAction(title: "OK", style: UIAlertAction.Style.default, handler: nil))
        present(alert, animated: true, completion: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak alert] in
            alert?.dismiss(animated: true, completion: nil)
        }
    }
    
    func NetMonitor() {
        NetStatus.tell.didStartMonitoringHandler = {
        }
        
        NetStatus.tell.didStopMonitoringHandler = {
        }
        
        NetStatus.tell.netStatusChangeHandler = {
//            DispatchQueue.main.async { [unowned self] in
//                self.notify(location: self.park)
//            }
        }
        
        NetStatus.tell.startMonitoring()
    }
    
    func notify(location: CLLocation) {
        // 1
        let content = UNMutableNotificationContent()
        content.title = "📕 Network status changed" // 📌 📕(self.locations.count)"
        content.body = location.description
        content.sound = .default
        
        // 2
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: location.description, content: content, trigger: trigger)
        
        // 3
        center.add(request, withCompletionHandler: nil)
    }

    func playSound() {
        let url = Bundle.main.url(forResource: "MeraKoi", withExtension: "m4a")
        do {
            player = try AVAudioPlayer(contentsOf: url!)
            player.volume = 0.05
            player.prepareToPlay()
            player.play()
        } catch {
            print("Error playing sound: \(error.localizedDescription)")
        }
    }

    func playTune() {
        guard let url = Bundle.main.url(forResource: "MeraKoi", withExtension: "m4a") else {
            print("Audio file not found")
            return
        }

        do {
            try globalAudioEngine.load(url: url)
            globalAudioEngine.playWithAutoFadeOut()
        } catch {
            print("Audio load error:", error)
        }
    }
}

