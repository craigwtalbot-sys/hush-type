import Combine
import SwiftUI
import AppKit
import FoundationModels
private typealias LocalState<T> = SwiftUI.State<T>

private let slate=Color(white:0.093)
private let fog=Color(white:0.665)
private let hair=Color.white.opacity(0.105)
private struct Studio:View{
 let host:Helper
 @LocalState var page=0
 @LocalState var query=""
 @LocalState var lexicon=""
 @LocalState var original=""
 @LocalState var notice=""
 @LocalState var polish=""
 @LocalState var confirmClear=false
 @LocalState var working=false
 @LocalState var selection:Date?
 @LocalState var refresh=0
 @LocalState var rawEntry=""
 @LocalState var info=""
 let tabs=["Overview","History","Dictionary","Preferences"]
 let symbols=["waveform","clock","character.book.closed","slider.horizontal.3"]
 let timer=Timer.publish(every:1,on:.main,in:.common).autoconnect()
 var days:[Date]{(0...6).reversed().map{Calendar.current.date(byAdding:.day,value:-$0,to:Date())!}}
 func number(_ date:Date)->Int{host.activity.daily[Activity.key(date)] ?? 0}
 var body:some View{
  HStack(spacing:0){
   VStack(alignment:.leading,spacing:6){
    HStack(spacing:8){Image(nsImage:Bundle.main.url(forResource:"Hush",withExtension:"icns").flatMap{NSImage(contentsOf:$0)} ?? NSApp.applicationIconImage).resizable().frame(width:39,height:39)
     Text("Hush Type").font(.system(size:17,weight:.semibold)).tracking(-0.6)}
      .padding(.bottom,24).padding(.leading,4)
    ForEach(0..<tabs.count,id:\.self){i in
     Button{page=i;query="";notice=""} label:{
      HStack(spacing:10){Image(systemName:symbols[i]).frame(width:18);Text(tabs[i]);Spacer()}
       .font(.system(size:13,weight:.medium)).foregroundStyle(page==i ? .white:fog)
       .padding(.horizontal,12).frame(height:35).contentShape(Rectangle())
       .background(RoundedRectangle(cornerRadius:8).fill(Color.white.opacity(page==i ? 0.105:0)))
     }.buttonStyle(.plain)
    }
    Spacer()
    VStack(alignment:.leading,spacing:7){
     Label("On this Mac",systemImage:"lock").font(.system(size:12,weight:.medium))
     Text("Qwen3-ASR 0.6B").font(.system(size:11,design:.monospaced)).foregroundStyle(fog)
    }.padding(10)
   }.padding(.horizontal,14).padding(.top,45).padding(.bottom,16).frame(width:191).background(Color(white:0.064))
   hair.frame(width:1)
   VStack(alignment:.leading,spacing:20){
    HStack{Text(tabs[page]).font(.system(size:26,weight:.semibold)).tracking(-0.9);Spacer()
     if page==0{Text(Date().formatted(.dateTime.weekday(.wide).month().day())).foregroundStyle(fog)}
     if page==1 || page==2 {TextField("Search "+tabs[page].lowercased(),text:$query).textFieldStyle(.roundedBorder).frame(width:205)}
    }
    if page==0 {overview}
    if page==1 {history}
    if page==2 {dictionary}
    if page==3 {preferences}
    if !notice.isEmpty{Text(notice).font(.callout).foregroundStyle(fog).lineLimit(2)}
   }.padding(.horizontal,32).padding(.top,42).padding(.bottom,24).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(slate)
  }.frame(minWidth:825,minHeight:600).preferredColorScheme(.dark).tint(.white)
   .onAppear{readDictionary()}
   .onReceive(NotificationCenter.default.publisher(for:Notification.Name("HushPage"))){n in
    if let i=n.object as? Int {page=i;query="";notice=""}
   }
   .onReceive(timer){_ in
    let state=String(host.historyRevision)+host.label.title+String(host.version)+String(host.history.count)+String(host.soundIndex)+String(host.pauseDelay)
    if info != state {info=state;refresh+=1;if notice=="Retrying locally…" && !host.busy {notice=host.pendingAudio().isEmpty ? "Recovered and copied":"Check the recovery list"} }
    if host.studio?.isVisible==true && page==2 && lexicon==original && !host.busy && host.recorder==nil {readDictionary()}
   }
   .idForRefresh(refresh)
 }
 func metric(_ title:String,_ value:String)->some View{
  VStack(alignment:.leading,spacing:5){Text(value).font(.system(size:23,weight:.medium,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
   Text(title).font(.system(size:12)).foregroundStyle(fog)}.frame(maxWidth:.infinity,alignment:.leading)
 }
 var overview:some View{
  let list=days
  let peak=max(1,list.map(number).max() ?? 0)
  let week=list.map(number).reduce(0,+)
  return VStack(alignment:.leading,spacing:17){
   HStack(alignment:.lastTextBaseline,spacing:9){
    Text(week.formatted()).font(.system(size:42,weight:.semibold,design:.rounded)).tracking(-1.6)
    Text("words in the last 7 days").foregroundStyle(fog)
    Spacer()
   }
   HStack(spacing:14){
    ForEach(list,id:\.self){date in
     let count=number(date)
     VStack(spacing:7){
      Text(count.formatted()).font(.system(size:11,design:.monospaced)).foregroundStyle(count==0 ? fog:.white)
      HStack(spacing:3){
       ForEach(0..<9,id:\.self){j in
        let k=[0.13,0.39,0.29,0.68,1.0,0.48,0.71,0.32,0.16][j]
        Capsule().fill(Color.white.opacity(count==0 ? 0.19:Calendar.current.isDateInToday(date) ? 1:0.62))
         .frame(width:3,height:3+85*k*sqrt(Double(count)/Double(peak)))
       }
      }.frame(height:90)
      Text(date.formatted(.dateTime.weekday(.abbreviated))).font(.caption).foregroundStyle(Calendar.current.isDateInToday(date) ? .white:fog)
     }.frame(maxWidth:.infinity).help(date.formatted(date:.abbreviated,time:.omitted))
    }
   }
   hair.frame(height:1)
   HStack{metric("Today",number(Date()).formatted());metric("All time",host.totals.words.formatted());metric("Spoken wpm",host.activity.speed>0 ? "\(host.activity.speed)":"—");metric("Est. saved",host.totals.saving(host.rate))}
   Text("Time saved assumes \(host.rate) typed wpm. Weekly activity starts with saved history.").font(.caption).foregroundStyle(fog)
   hair.frame(height:1)
   HStack{Text("Recent dictations").font(.headline);Spacer();Button("View history"){page=1}.buttonStyle(.plain).foregroundStyle(fog)}
   if host.history.isEmpty{Text("Tap Fn and speak to start your first dictation.").foregroundStyle(fog)}
   ForEach(Array(host.history.prefix(2)),id:\.when){entry in
    HStack{Text(entry.text).lineLimit(1);Spacer();Button{copy(entry.text)}label:{Image(systemName:"doc.on.doc")}.buttonStyle(.plain).help("Copy full text")}
   }
   let pending=host.pendingAudio()
   if !pending.isEmpty{Button("Recover audio (\(pending.count))"){page=1}}
   Spacer(minLength:0)
  }
 }
 func versionCard(_ title:String,_ text:String,_ icon:String)->some View{
  VStack(alignment:.leading,spacing:9){
   HStack{
    Label(title,systemImage:icon).font(.system(size:12,weight:.medium)).foregroundStyle(fog)
    Spacer()
    Button{copy(text)}label:{Image(systemName:"doc.on.doc").frame(width:20,height:20)}
     .buttonStyle(.plain).help("Copy "+title).accessibilityLabel("Copy "+title)
   }
   Text(text).textSelection(.enabled).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
  }.padding(13).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
   .background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:10))
   .overlay(RoundedRectangle(cornerRadius:10).stroke(hair,lineWidth:0.6))
 }
 func comparison(_ entry:Helper.Entry)->some View{
  let status=entry.aiDraft != nil ? "AI edit used":host.reviewing==entry.when ? "Checking with AI…":entry.review ?? "No AI edit used"
  return VStack(alignment:.leading,spacing:9){
   HStack{
    Text(entry.when.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(fog)
    Spacer()
    if entry.original != nil {Label(status,systemImage:"sparkles").font(.caption).foregroundStyle(fog)}
    Button("Polish"){refine(entry)}.disabled(working || host.busy || host.recorder != nil).help("Preview an edit using Apple’s on-device model")
    Button("Copy"){copy(entry.text)}.help("Copy final text")
   }
   if let original=entry.original {
    HStack(alignment:.top,spacing:10){
     versionCard("Original transcript",original,"waveform")
     versionCard("Final text",entry.text,"text.alignleft")
    }.fixedSize(horizontal:false,vertical:true)
    if let draft=entry.aiDraft,draft != entry.text {versionCard("AI edit before formatting",draft,"sparkles").fixedSize(horizontal:false,vertical:true)}
    if let suggestion=entry.suggestion {versionCard("AI suggestion · Not inserted",suggestion,"sparkles").fixedSize(horizontal:false,vertical:true)}
    HStack(spacing:6){
     Image(systemName:"clock")
     Text(entry.timing ?? "Timing unavailable")
     if entry.aiDraft==nil {Text(original==entry.text ? "· Unchanged":"· Local cleanup")}
    }.font(.caption).foregroundStyle(fog)
   }else{
    Text(entry.text).textSelection(.enabled).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
    Text("Original transcript unavailable for this older entry").font(.caption).foregroundStyle(fog)
   }
  }
 }
 func copy(_ s:String){host.copyText(s);notice="Copied to clipboard"}
 var history:some View{
  let results=host.history.filter{entry in
   query.isEmpty || [entry.text,entry.original,entry.aiDraft,entry.suggestion].compactMap{$0}.contains{$0.localizedCaseInsensitiveContains(query)}
  }
  return ScrollView{
   VStack(alignment:.leading,spacing:14){
    ForEach(host.pendingAudio(),id:\.self){url in
     HStack{Label("Recording awaiting retry",systemImage:"waveform.badge.exclamationmark");Spacer()
      Button("Retry and copy"){host.retry(url);notice="Retrying locally…"}}
    }
    if results.isEmpty{Text("No matching dictations").foregroundStyle(fog).frame(maxWidth:.infinity,alignment:.leading)}
    ForEach(results,id:\.when){entry in
     VStack(alignment:.leading,spacing:8){
      comparison(entry)
      if selection==entry.when {
       if working {ProgressView().controlSize(.small)}
       else if !polish.isEmpty {
        VStack(alignment:.leading,spacing:10){
         Text("On-device preview · Check names and numbers").font(.caption).foregroundStyle(fog)
         Text(polish).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
         HStack{Button("Copy edit"){copy(polish)};Button("Dismiss"){selection=nil;polish=""}}
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
       }
      }
     }
     hair.frame(height:1)
    }
    HStack{
     Text("Last 10 dictations · Saved on this Mac").font(.caption).foregroundStyle(fog)
     Spacer()
     Button("Clear History…"){confirmClear=true}.disabled(host.history.isEmpty && host.savedOK)
      .alert("Clear dictation history?",isPresented:$confirmClear){
       Button("Cancel",role:.cancel){}
       Button("Clear History",role:.destructive){host.clearHistory();selection=nil;polish="";query=""}
      }
    }
   }.padding(.trailing,8)
  }
 }
 func refine(_ entry:Helper.Entry){
  selection=entry.when;working=true;notice="";polish=""
  Task{@MainActor in
   do{let result=try await EditSpeech.polish(entry.text);polish=result}
   catch{notice="Local polish is unavailable for this text. The original is unchanged."}
   working=false
  }
 }
 func readDictionary(){
  guard let s=try? String(contentsOf:host.dictionaryURL,encoding:.utf8) else{return}
  if s != original {lexicon=s;original=s}
 }
 var dictionary:some View{
  let rows=lexicon.components(separatedBy:"\n")
  let hits=rows.indices.filter{!rows[$0].isEmpty && !rows[$0].hasPrefix("#") && (query.isEmpty || rows[$0].localizedCaseInsensitiveContains(query))}
  return VStack(alignment:.leading,spacing:14){
   HStack{Text("\(hits.count) entries").foregroundStyle(fog);Spacer()
    if host.undoRange(lexicon) != nil {Button("Undo last learned correction"){host.undoLearning();readDictionary()}.disabled(lexicon != original)}
    Button("Open text file"){host.editDictionary()}
   }
   HStack{TextField("Spelling | alternate form",text:$rawEntry).textFieldStyle(.roundedBorder)
    Button("Add"){if !lexicon.hasSuffix("\n"){lexicon+="\n"};lexicon+=rawEntry+"\n";rawEntry="";query=""}.disabled(rawEntry.trimmingCharacters(in:.whitespaces).isEmpty)}
   ScrollView{
    LazyVStack(alignment:.leading,spacing:8){
     ForEach(hits,id:\.self){i in
      HStack{
       let learned=i>0 && rows[i-1]==host.learnedMarker
       Image(systemName:learned ? "sparkles":"character.book.closed").foregroundStyle(fog).frame(width:18).help(learned ? "Learned from an edit":"Dictionary entry")
       TextField("Preferred spelling",text:Binding(get:{let a=lexicon.components(separatedBy:"\n");return a.indices.contains(i) ? a[i]:""},set:{s in var a=lexicon.components(separatedBy:"\n");if a.indices.contains(i){a[i]=s;lexicon=a.joined(separator:"\n")}})).textFieldStyle(.plain)
       if learned{Text("Learned").font(.caption).foregroundStyle(fog)}
       Button{var a=rows;a.remove(at:i);if learned{a.remove(at:i-1)};lexicon=a.joined(separator:"\n")}label:{Image(systemName:"minus.circle")}.buttonStyle(.plain).help("Remove entry")
      }.frame(height:24)
      hair.frame(height:1)
     }
    }.padding(.trailing,8)
   }
   HStack{Text("Preferred spelling first. Separate variants with |.").font(.caption).foregroundStyle(fog);Spacer()
    Button("Revert"){lexicon=original;readDictionary()}.disabled(lexicon==original)
    Button("Save"){save()}.disabled(lexicon==original)}
  }
 }
 func save(){
  do{
   let current=try String(contentsOf:host.dictionaryURL,encoding:.utf8)
   guard current==original || current.hasPrefix(original) else {notice="Dictionary changed elsewhere. Revert to reload before editing.";return}
   let merged=lexicon+(lexicon.hasSuffix("\n") ? "":"\n")+String(current.dropFirst(original.count))
   try host.updateFile(merged);lexicon=merged;original=merged;host.buildMenu();notice="Dictionary saved"
  }catch{notice="Unable to save changes"}
 }
 func bool(_ key:String,inverted:Bool=false)->Binding<Bool>{
  Binding(get:{host.prefs.bool(forKey:key) != inverted},set:{host.prefs.set($0 != inverted,forKey:key);if key=="disableLearning"{host.stopLearning()};if !host.autoPolish {host.stopReview();_=host.live.cancel()};host.buildMenu();refresh+=1})
 }
 func numberPref(_ key:String,_ fallback:Double)->Binding<Double>{
  Binding(get:{(host.prefs.object(forKey:key) as? NSNumber)?.doubleValue ?? fallback},set:{host.prefs.set($0,forKey:key);refresh+=1})
 }
 var preferences:some View{
  Form{
   Section("Writing"){
    Picker("Formatting",selection:Binding(get:{host.style},set:{host.prefs.set($0.rawValue,forKey:"style");refresh+=1})){ForEach(Style.allCases,id:\.self){Text($0.rawValue).tag($0)}}
    Toggle("Instant cleanup",isOn:bool("cleanupOff",inverted:true))
    Toggle("Automatic local polish",isOn:bool("autoPolishOff",inverted:true)).disabled(!host.cleanup)
    Text("Instant cleanup trims false starts. During pauses, Apple’s on-device model edits completed phrases. Only ready edits are pasted. Later suggestions appear in History.").font(.caption).foregroundStyle(fog)
    Picker("Sentence endings",selection:Binding(get:{host.mode},set:{host.prefs.set($0,forKey:"continuationMode");host.tail="";refresh+=1})){
     Text("Keep punctuation").tag(0);Text("Continue unfinished thoughts").tag(1);Text("Leave final periods off").tag(2)
    }
    Toggle("Smart corrections",isOn:bool("disableSmart",inverted:true))
    Toggle("Learn from corrections",isOn:bool("disableLearning",inverted:true))
    Toggle("Voice commands",isOn:bool("commandsOff",inverted:true))
    Text("Say “new paragraph” or “new line” in a dictation. Say “scratch that”, “undo last dictation”, “capitalize that”, “make that a bullet list” or “copy that” separately.").font(.caption).foregroundStyle(fog)
   }
   Section("Recording"){
    Picker("Start sound",selection:Binding(get:{host.soundIndex},set:{let row=NSMenuItem();row.tag=$0;host.chooseSound(row);refresh+=1})){ForEach(host.soundNames.indices,id:\.self){Text(host.soundNames[$0]).tag($0)}}
    Toggle("Soft finish sound",isOn:bool("muteFinish",inverted:true))
    Toggle("Animate recording and confirmation",isOn:bool("motionOff",inverted:true))
    Slider(value:numberPref("sensitivity",0),in:-10...10,step:1){Text("Speech sensitivity")}
    Slider(value:numberPref("frost",0.42),in:0...1){Text("Background blur")}
    Slider(value:numberPref("glass",0.22),in:0.05...0.9){Text("Glass opacity")}
    Picker("Pause before break",selection:Binding(get:{host.pauseDelay},set:{host.prefs.set($0,forKey:"pauseDelay");host.buildMenu();refresh+=1})){ForEach([0.0,1.5,2,3,4],id:\.self){Text($0==0 ? "Off":"\($0.formatted()) seconds").tag($0)}}
    Toggle("Use single line breaks",isOn:bool("singleLine"))
    Picker("Typing speed",selection:Binding(get:{host.rate},set:{host.prefs.set($0,forKey:"typingWPM");host.buildMenu();refresh+=1})){ForEach([25,30,35,40,45,50,55,60,70,80,90,100,120],id:\.self){Text("\($0) wpm").tag($0)}}
   }
   Section("Mac permissions"){
    HStack{Button("Microphone settings"){host.mic()};Button("Accessibility settings"){host.access()}}
   }
   Section("Local storage"){
    Text("Failed recordings are available for retry for up to 24 hours. Successful audio is removed after transcription.").font(.caption)
    Button("Discard failed recordings…"){host.discardFailed();refresh+=1}
   }
  }.formStyle(.grouped).scrollContentBackground(.hidden)
 }
}
private extension View{
 func idForRefresh(_ n:Int)->some View {self.environment(\.hushRevision,n)}
}
private struct Revision:EnvironmentKey{static let defaultValue=0}
private extension EnvironmentValues{var hushRevision:Int{get{self[Revision.self]}set{self[Revision.self]=newValue}}}
extension Helper{
 @objc func dashboard(){openPage(0)}
 @objc func openHistory(){openPage(1)}
 func openPage(_ index:Int){
  if let w=studio {w.makeKeyAndOrderFront(nil);NotificationCenter.default.post(name:Notification.Name("HushPage"),object:index);NSApp.activate(ignoringOtherApps:true);return}
  let view=NSHostingController(rootView:Studio(host:self,page:index))
  let w=NSWindow(contentViewController:view)
  w.styleMask=[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView]
  w.title="Hush Type";w.titleVisibility = .hidden;w.titlebarAppearsTransparent=true;w.isReleasedWhenClosed=false
  w.appearance=NSAppearance(named:.darkAqua);w.setContentSize(NSSize(width:884,height:656));w.center()
  studio=w;w.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
 }
}
