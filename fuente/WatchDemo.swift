import SwiftUI
import WatchKit
import CoreMotion
import CoreLocation
import HealthKit
import Network
import WatchConnectivity
import AVFoundation
import Combine

@MainActor final class Lab: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published var acceleration="Stopped"
    @Published var gyro="Stopped"
    @Published var altitude="Stopped"
    @Published var pedometer="Stopped"
    @Published var gps="Not tested"
    @Published var pulse="Not tested"
    @Published var network="Not tested"
    @Published var mic="Not tested"
    @Published var speaker="Not tested"
    @Published var level=0.0
    @Published var running=false
    let motion=CMMotionManager(), alt=CMAltimeter(), steps=CMPedometer(), loc=CLLocationManager(), health=HKHealthStore()
    var monitor:NWPathMonitor?, engine:AVAudioEngine?, audio:AVAudioPlayer?
    var locationRequested=false
    private var micGeneration=UUID()
    override init(){super.init();loc.delegate=self;loc.desiredAccuracy=kCLLocationAccuracyBest}
    func startMotion(){
        stopMotion();running=true;motion.accelerometerUpdateInterval=0.25;motion.gyroUpdateInterval=0.25
        if motion.isAccelerometerAvailable{motion.startAccelerometerUpdates(to:.main){[weak self] d,_ in if let a=d?.acceleration{self?.acceleration=String(format:"X %.2f Y %.2f Z %.2f g",a.x,a.y,a.z)}}}else{acceleration="Unavailable"}
        if motion.isGyroAvailable{motion.startGyroUpdates(to:.main){[weak self] d,_ in if let a=d?.rotationRate{self?.gyro=String(format:"X %.2f Y %.2f Z %.2f rad/s",a.x,a.y,a.z)}}}else{gyro="Unavailable"}
        if CMAltimeter.isRelativeAltitudeAvailable(){alt.startRelativeAltitudeUpdates(to:.main){[weak self] d,e in if let d{self?.altitude=String(format:"Δ %.1f m · %.1f kPa",d.relativeAltitude.doubleValue,d.pressure.doubleValue)}else if e != nil {self?.altitude="Access unavailable"}}}else{altitude="Unavailable"}
        if CMPedometer.isStepCountingAvailable(){steps.startUpdates(from:Date()){[weak self] d,e in Task{@MainActor in if let d{self?.pedometer="\(d.numberOfSteps) steps"}else if e != nil{self?.pedometer="Access unavailable"}}}}else{pedometer="Unavailable"}
    }
    func stopMotion(){motion.stopAccelerometerUpdates();motion.stopGyroUpdates();alt.stopRelativeAltitudeUpdates();steps.stopUpdates();running=false}
    func testGPS(){locationRequested=true;switch loc.authorizationStatus{
        case .notDetermined:loc.requestWhenInUseAuthorization()
        case .authorizedAlways,.authorizedWhenInUse:gps="Finding signal";loc.requestLocation()
        default:gps="Access unavailable";locationRequested=false
    }}
    func locationManagerDidChangeAuthorization(_ manager:CLLocationManager){
        guard locationRequested else{return}
        switch manager.authorizationStatus {
        case .authorizedAlways,.authorizedWhenInUse: gps="Finding signal";manager.requestLocation()
        case .denied,.restricted: gps="Access unavailable";locationRequested=false
        default: break
        }
    }
    func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]){locationRequested=false;if let l=locations.last{gps=String(format:"Accuracy ±%.0f m",max(l.horizontalAccuracy,0))}}
    func locationManager(_ manager:CLLocationManager,didFailWithError error:Error){locationRequested=false;gps="No signal now"}
    func testPulse(){
        guard HKHealthStore.isHealthDataAvailable(),let hr=HKObjectType.quantityType(forIdentifier:.heartRate) else{pulse="Unavailable";return}
        pulse="Waiting for permission"
        health.requestAuthorization(toShare:[],read:[hr]){[weak self] _,err in Task{@MainActor in
            guard let self else{return};guard err==nil else{self.pulse="Health access unavailable";return}
            let predicate=HKQuery.predicateForSamples(withStart:Date().addingTimeInterval(-300),end:Date())
            let q=HKSampleQuery(sampleType:hr,predicate:predicate,limit:1,sortDescriptors:[NSSortDescriptor(key:HKSampleSortIdentifierEndDate,ascending:false)]){_,r,_ in Task{@MainActor in
                if let v=r?.first as? HKQuantitySample{self.pulse=String(format:"%.0f bpm · recent",v.quantity.doubleValue(for:HKUnit.count().unitDivided(by:.minute())))}else{self.pulse="No recent sample or access"}
            }};self.health.execute(q)
        }}
    }
    func testNetwork(){monitor?.cancel();let m=NWPathMonitor();monitor=m;m.pathUpdateHandler={[weak self] p in Task{@MainActor in self?.network=(p.status == .satisfied ? "Connected":"Offline")+" · "+(p.usesInterfaceType(.wifi) ? "Wi‑Fi":p.usesInterfaceType(.cellular) ? "Cellular":"Other interface")}};m.start(queue:DispatchQueue(label:"watchdemo.net"))}
    // User-triggered real-time level meter, no file or audio retained.
    func testMic(){stopMic();audio?.stop();audio=nil;let generation=micGeneration;mic="Waiting for permission";AVAudioApplication.requestRecordPermission{[weak self] ok in Task{@MainActor in
        guard let self,self.micGeneration==generation else{return}
        guard ok else{self.mic="Permission denied";return}
        do{try AVAudioSession.sharedInstance().setCategory(.record);try AVAudioSession.sharedInstance().setActive(true)
            let e=AVAudioEngine();let input=e.inputNode,format=input.outputFormat(forBus:0)
            guard format.sampleRate>0,format.channelCount>0 else{self.stopMic();self.mic="No input";return}
            input.installTap(onBus:0,bufferSize:512,format:format){[weak self] buffer,_ in
                guard let ch=buffer.floatChannelData?.pointee,buffer.frameLength>0 else{return};var sum:Float=0
                for i in 0..<Int(buffer.frameLength){sum+=ch[i]*ch[i]}
                let rms=sqrt(sum/Float(buffer.frameLength));Task{@MainActor in if self?.micGeneration == generation {self?.level=Double(min(1,rms*8))}}
            };self.engine=e;try e.start();self.mic="Level for 3 seconds"
            try? await Task.sleep(nanoseconds:3_000_000_000);if self.engine===e {self.stopMic()}
        }catch{self.stopMic();self.mic="Unavailable"}
    }}}
    func stopMic(){micGeneration=UUID();if let e=engine{e.stop();e.inputNode.removeTap(onBus:0);engine=nil};try? AVAudioSession.sharedInstance().setActive(false);level=0;mic="Measurement stopped"}
    func testSpeaker(){
        stopMic()
        let rate=22050,n=4410
        var wav=Data()
        func bytes(_ text:String){wav.append(contentsOf:text.utf8)}
        func num<T:FixedWidthInteger>(_ x:T){var v=x.littleEndian;withUnsafeBytes(of:&v){wav.append(contentsOf:$0)}}
        bytes("RIFF");num(UInt32(36+n*2));bytes("WAVEfmt ");num(UInt32(16));num(UInt16(1));num(UInt16(1));num(UInt32(rate));num(UInt32(rate*2));num(UInt16(2));num(UInt16(16));bytes("data");num(UInt32(n*2))
        for i in 0..<n {let ramp=min(1.0,Double(min(i,n-i-1))/100.0);let v=sin(2*Double.pi*600*Double(i)/Double(rate))*ramp*3000;num(Int16(v))}
        do{try AVAudioSession.sharedInstance().setCategory(.playback);try AVAudioSession.sharedInstance().setActive(true);let a=try AVAudioPlayer(data:wav);audio=a;speaker=a.play() ? "Brief tone sent":"No output";Task{@MainActor in try? await Task.sleep(nanoseconds:500_000_000);if self.audio===a {self.audio=nil;try? AVAudioSession.sharedInstance().setActive(false)}}}catch{speaker="Output unavailable"}
    }
    func stop(){stopMotion();stopMic();audio?.stop();audio=nil;monitor?.cancel();monitor=nil;locationRequested=false;loc.stopUpdatingLocation()}
}
struct Card<C:View>:View {
    let title:String,icon:String; @ViewBuilder var content:C
    var body:some View{VStack(alignment:.leading,spacing:7){Label(title,systemImage:icon).font(.headline).foregroundStyle(.cyan);content}.padding(9).frame(maxWidth:.infinity,alignment:.leading).background(.quaternary,in:RoundedRectangle(cornerRadius:15))}
}
struct Demo:View {
    @StateObject private var lab=Lab()
    @Environment(\.scenePhase) private var scenePhase
    @State private var crown=0.0
    @State private var battery:Float = -1
    @State private var colorTest=false
    @State private var phone="Not tested"
    var body:some View{ScrollView{VStack(spacing:8){
        Text("Pablo Watch Demo").font(.title2.bold())
        Text("Hardware lab").font(.caption2).foregroundStyle(.secondary)
        Card(title:"Welcome",icon:"sparkles"){
            Text("Explore your watch one test at a time. Scroll to choose a feature.").font(.caption)
            Text("Try the Digital Crown and haptics first. Sensor permissions are optional and requested only when you start a related test.").font(.caption2).foregroundStyle(.secondary)
            Text("No account, cloud service or saved readings. Results depend on your hardware and permissions.").font(.caption2)
        }
        Card(title:"Device",icon:"applewatch"){
            Text("Read local device details; no identity is collected.").font(.caption2).foregroundStyle(.secondary)
            Text("watchOS "+WKInterfaceDevice.current().systemVersion).font(.caption)
            Text(String(format:"%.0f × %.0f pt",WKInterfaceDevice.current().screenBounds.width,WKInterfaceDevice.current().screenBounds.height)).font(.caption2)
            Text(battery>=0 ? "Battery \(Int(battery*100))%" : "Battery not read").font(.caption)
            Button("Check battery"){WKInterfaceDevice.current().isBatteryMonitoringEnabled=true;battery=WKInterfaceDevice.current().batteryLevel}
        }
        Card(title:"Digital Crown",icon:"dial.medium"){Text("Tap the number, then rotate the Crown.").font(.caption2);Text("\(Int(crown))").font(.title.monospacedDigit()).focusable().digitalCrownRotation($crown,from:0,through:100,by:1,sensitivity:.medium,isContinuous:false,isHapticFeedbackEnabled:true);ProgressView(value:crown,total:100)}
        Card(title:"Haptics",icon:"waveform.path"){Button("Click"){WKInterfaceDevice.current().play(.click)};Button("Success"){WKInterfaceDevice.current().play(.success)};Button("Notification"){WKInterfaceDevice.current().play(.notification)}}
        Card(title:"Touch screen",icon:"hand.tap"){Button("Change color"){colorTest.toggle()};RoundedRectangle(cornerRadius:8).fill(colorTest ? Color.blue:Color.green).frame(height:38).onTapGesture{colorTest.toggle()}}
        Card(title:"Motion",icon:"gyroscope"){
            Text("Start to see live movement and step readings. Allow Motion & Fitness if prompted; stop when finished.").font(.caption2).foregroundStyle(.secondary)
            Text("Accelerometer\n"+lab.acceleration).font(.caption2.monospacedDigit());Text("Gyroscope\n"+lab.gyro).font(.caption2.monospacedDigit());Text("Altimeter\n"+lab.altitude).font(.caption2.monospacedDigit());Text("Pedometer\n"+lab.pedometer).font(.caption2.monospacedDigit());Button(lab.running ? "Stop":"Start readings"){if lab.running{lab.stopMotion()}else{lab.startMotion()}}
        }
        Card(title:"GPS",icon:"location"){Text("Optional location permission. Only accuracy is displayed.").font(.caption2).foregroundStyle(.secondary);Text(lab.gps).font(.caption2);Button("Check GPS"){lab.testGPS()}}
        Card(title:"Heart rate",icon:"heart"){Text("Allow Health read access if desired. This looks for a recent sample; it does not start a live measurement.").font(.caption2).foregroundStyle(.secondary);Text(lab.pulse).font(.caption2);Button("Read recent sample"){lab.testPulse()};Text("Educational, not medical advice.").font(.caption2).foregroundStyle(.secondary)}
        Card(title:"Microphone",icon:"mic"){Text("Allow microphone access for a three-second level meter. No audio is recorded or uploaded.").font(.caption2).foregroundStyle(.secondary);Text(lab.mic).font(.caption2);ProgressView(value:lab.level);Button("Measure for 3 s"){lab.testMic()}}
        Card(title:"Audio output",icon:"speaker.wave.2"){Text(lab.speaker).font(.caption2);Button("Play brief tone"){lab.testSpeaker()}}
        Card(title:"Connectivity",icon:"wifi"){Text("Shows the local network path and API availability, not internet speed or iPhone pairing.").font(.caption2).foregroundStyle(.secondary);Text(lab.network).font(.caption2);Button("Check network"){lab.testNetwork()};Text(phone).font(.caption2);Button("Check API support"){phone=WCSession.isSupported() ? "WatchConnectivity supported":"Unavailable"}}
        Card(title:"Compatibility",icon:"info.circle"){Text("Features vary by watch model. This demo does not access compass, blood oxygen, wrist temperature or ECG.").font(.caption2);Text("Readings are not saved or sent.").font(.caption2)}
    }.padding(.horizontal,3)}.onDisappear{lab.stop()}.onChange(of:scenePhase){_,phase in if phase == .background {lab.stop()}}}
}
@main struct PabloWatchDemo:App {var body:some Scene{WindowGroup{Demo()}}}
