import SwiftUI
import CoreLocation
import MapKit

struct SavedRun: Codable, Identifiable {
    let id: UUID
    let date: Date
    let seconds: Double
    let meters: Double
    let coordinates: [Point]
}
struct Point: Codable {
    let lat: Double
    let lon: Double
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}
@MainActor final class RunModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var points:[Point]=[]
    @Published var meters=0.0
    @Published var seconds=0.0
    @Published var active=false
    @Published var paused=false
    @Published var runs:[SavedRun]=[]
    private let gps=CLLocationManager()
    private var start:Date?
    private var pauseDate:Date?
    private var elapsedBeforePause=0.0
    private var file:URL { FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("runs.json") }
    override init() { super.init(); gps.delegate=self; gps.activityType = .fitness; gps.desiredAccuracy=kCLLocationAccuracyBest; gps.distanceFilter=3; gps.pausesLocationUpdatesAutomatically=false; load() }
    func begin() {
        guard !active else{return}
        if gps.authorizationStatus == .notDetermined { gps.requestWhenInUseAuthorization(); return }
        guard gps.authorizationStatus == .authorizedAlways || gps.authorizationStatus == .authorizedWhenInUse else{return}
        points=[]; meters=0; seconds=0; elapsedBeforePause=0; start=Date(); active=true; paused=false
        gps.allowsBackgroundLocationUpdates=true; gps.startUpdatingLocation()
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if !active && (manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse) { /* Start is user initiated. */ } }
    func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]) {
        guard active && !paused else{return}
        for loc in locations where loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy < 50 {
            if let last=points.last {
                let old=CLLocation(latitude:last.lat,longitude:last.lon)
                let delta=loc.distance(from:old)
                if delta < 100 && loc.timestamp.timeIntervalSince1970 > (start?.timeIntervalSince1970 ?? 0) { meters += delta } else { continue }
            }
            points.append(Point(lat:loc.coordinate.latitude,lon:loc.coordinate.longitude))
        }
        tick()
    }
    func tick(){ if active && !paused, let start { seconds=elapsedBeforePause + Date().timeIntervalSince(start) } }
    func togglePause(){ if paused { start=Date(); paused=false; gps.startUpdatingLocation() } else { tick(); elapsedBeforePause=seconds; paused=true; gps.stopUpdatingLocation() } }
    func finish(){
        tick(); gps.stopUpdatingLocation(); gps.allowsBackgroundLocationUpdates=false
        let run=SavedRun(id:UUID(),date:Date(),seconds:seconds,meters:meters,coordinates:points)
        runs.insert(run,at:0); save(); active=false; paused=false; start=nil
    }
    func load(){ if let data=try? Data(contentsOf:file),let decoded=try? JSONDecoder().decode([SavedRun].self,from:data){runs=decoded} }
    func save(){ if let data=try? JSONEncoder().encode(runs){try? data.write(to:file,options:.atomic)} }
}
struct ContentView: View {
    @StateObject private var model=RunModel()
    private let timer=Timer.publish(every:1,on:.main,in:.common).autoconnect()
    var body:some View {
        TabView {
            NavigationStack { ScrollView { VStack(spacing:18) {
                Map { if model.points.count>1 { MapPolyline(coordinates:model.points.map(\.coordinate)).stroke(.blue,lineWidth:5) } }
                    .frame(height:280).clipShape(RoundedRectangle(cornerRadius:16))
                HStack { stat("Километры",String(format:"%.2f",model.meters/1000)); stat("Время",time(model.seconds)) }
                HStack { stat("Темп",model.meters>10 ? pace(model.seconds/(model.meters/1000)) : "--:--"); stat("GPS-точки","\(model.points.count)") }
                if model.active {
                    Button(model.paused ? "Продолжить" : "Пауза"){model.togglePause()}.buttonStyle(.bordered)
                    Button("Завершить пробежку"){model.finish()}.buttonStyle(.borderedProminent).tint(.red)
                } else { Button("Начать пробежку"){model.begin()}.buttonStyle(.borderedProminent) }
                Text("GPS-запись не требует мобильного интернета.").font(.footnote).foregroundStyle(.secondary)
            }.padding() }.navigationTitle("Пробежка") }
            NavigationStack { List {
                ForEach(model.runs) { run in VStack(alignment:.leading,spacing:5) {
                    Text(run.date.formatted(date:.long,time:.shortened)).font(.headline)
                    Text(String(format:"%.2f км · %@ · %@ мин/км",run.meters/1000,time(run.seconds),pace(run.seconds/max(run.meters/1000,0.001)))).foregroundStyle(.secondary)
                    Map { if run.coordinates.count>1 { MapPolyline(coordinates:run.coordinates.map(\.coordinate)).stroke(.blue,lineWidth:4) } }.frame(height:150)
                } }
                .onDelete { offsets in model.runs.remove(atOffsets:offsets); model.save() }
            }.navigationTitle("История") }
        }.onReceive(timer){_ in model.tick()}
    }
    func stat(_ title:String,_ value:String)->some View { VStack { Text(title).foregroundStyle(.secondary); Text(value).font(.title2.monospacedDigit().bold()) }.frame(maxWidth:.infinity) }
    func time(_ value:Double)->String { let n=max(0,Int(value)); return String(format:"%02d:%02d:%02d",n/3600,(n%3600)/60,n%60) }
    func pace(_ value:Double)->String { guard value.isFinite && value>0 else{return "--:--"}; let n=Int(value); return String(format:"%d:%02d",n/60,n%60) }
}
