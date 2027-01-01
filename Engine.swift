import AppKit
import AVFoundation
struct InsertionRecord {
 let pid:pid_t
 let field:AXUIElement
 let start:Int
 let text:String
}
struct Activity:Codable {
 var daily:[String:Int]=[:]
 var seconds:Double=0
 var words=0
 static func key(_ date:Date)->String{
  let c=Calendar.current.dateComponents([.year,.month,.day],from:date)
  return "\(c.year!)-\(c.month!)-\(c.day!)"
 }
 mutating func add(_ text:String,seconds duration:Double){
  let n=text.split(whereSeparator:{$0.isWhitespace}).filter{$0.contains{$0.isLetter || $0.isNumber}}.count
  daily[Self.key(Date()),default:0]+=n
  if duration>0 {words+=n;seconds+=duration}
 }
 var speed:Int { seconds>0 ? Int((Double(words)*60/seconds).rounded()):0 }
}
extension Helper {
 var commands:Bool{!prefs.bool(forKey:"commandsOff")}
 var autoPolish:Bool{cleanup && !prefs.bool(forKey:"autoPolishOff")}
 func stopReview(){
  historyEdit?.cancel();historyEdit=nil;reviewing=nil;historyRevision+=1
 }
 func suggestEdit(){
  guard autoPolish,let entry=history.first else{return}
  stopReview();reviewing=entry.when
  historyEdit=Task.detached(priority:.background){[weak self] in
   var lines=entry.text.components(separatedBy:"\n")
   var status="AI skipped"
   for i in lines.indices where LocalEdits.eligible(lines[i]){
    guard !Task.isCancelled else{return}
    do{
     let output=try await EditSpeech.polish(lines[i])
     if let checked=LocalEdits.checked(lines[i],output){lines[i]=checked}
     else if output.trimmingCharacters(in:.whitespacesAndNewlines) != lines[i]{status="AI edit filtered"}
     else if status=="AI skipped"{status="AI reviewed · No change"}
    }catch{status="AI unavailable"}
   }
   let edit=lines.joined(separator:"\n"),outcome=status
   guard !Task.isCancelled else{return}
   await MainActor.run{[weak self] in
    guard let self,!Task.isCancelled,self.autoPolish,self.reviewing==entry.when,
     let i=self.history.firstIndex(where:{$0.when==entry.when && $0.text==entry.text}) else{return}
    self.reviewing=nil;self.historyRevision+=1
    self.history[i].review=edit==entry.text ? outcome:"AI suggestion · Copy only"
    if edit != entry.text {self.history[i].suggestion=edit}
    self.saveHistory()
   }
  }
 }
 var cleanup:Bool{!prefs.bool(forKey:"cleanupOff")}
 var motion:Bool{!prefs.bool(forKey:"motionOff") && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion}
 var style:Style{Style(rawValue:prefs.string(forKey:"style") ?? "") ?? .auto}
 var boost:Double{prefs.double(forKey:"sensitivity")}
 func loadActivity(){
  if let d=prefs.data(forKey:"activityV2"),let a=try? JSONDecoder().decode(Activity.self,from:d){activity=a;return}
  for e in history {activity.daily[Activity.key(e.when),default:0]+=e.text.split(whereSeparator:{$0.isWhitespace}).count}
  if Calendar.current.isDateInToday(totals.day){activity.daily[Activity.key(Date())]=totals.today}
 }
 func updateActivity(_ text:String){
  activity.add(text,seconds:audioTime)
  prefs.set(try? JSONEncoder().encode(activity),forKey:"activityV2")
 }
 func warmRecorder(){
  guard recorder==nil,primed==nil,AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else{return}
  primed=try? newRecorder()
 }
 func newRecorder() throws ->AVAudioRecorder{
  let rec=try AVAudioRecorder(url:wav,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:16000,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false])
  rec.delegate=self;rec.isMeteringEnabled=true;return rec
 }
 func liveTick(_ r:AVAudioRecorder,_ db:Float){
  let time=r.currentTime,delay=pauseDelay
  guard delay>0 else{return}
  if db > -44-Float(boost) {
   live.spoken=true
   if live.indicator && !live.submitted {live.submitted=true;live.early=false
    let current=live
    DispatchQueue.main.asyncAfter(deadline:.now()+0.55){[weak self] in
     guard let self=self,self.recorder===r,self.live===current,let bytes=try? Data(contentsOf:wav) else{return}
     current.preview(bytes,pause:delay)
    }
   }
   live.lastVoice=time;live.indicator=false;live.submitted=false;wave.breakMark=false
  }else if live.spoken && !live.indicator {
   let gap=time-live.lastVoice
   let paragraph=gap>=delay
   if paragraph {live.indicator=true;wave.breakMark=true}
   // At most one speculative prefix per paragraph. This does not change
   // paragraph boundaries or create new line breaks at short hesitations.
   if live.automatic && (paragraph || (!live.early && gap>=1.35 && live.lastVoice>=2.0)) {
    live.early=true
    let current=live
    DispatchQueue.global(qos:.utility).async{
     if let bytes=try? Data(contentsOf:wav){current.preview(bytes,pause:delay,quietEnd:true)}
    }
   }
  }
 }
 func animateIn(){
  guard motion,let layer=panel.contentView?.layer else{return}
  let a=CASpringAnimation(keyPath:"transform.scale")
  a.fromValue=0.86;a.toValue=1;a.damping=18;a.stiffness=370;a.mass=0.55;a.duration=0.32
  layer.add(a,forKey:"arrival")
 }
 func processing(){
  meter?.invalidate();meter=nil;wave.breakMark=false
  guard motion else{endWave();return}
  wave.processing=true;wave.needsDisplay=true
  let t=Timer(timeInterval:1.0/30,repeats:true){[weak self] _ in self?.wave.needsDisplay=true}
  meter=t;RunLoop.main.add(t,forMode:.common)
 }
 func success(){
  guard motion,!busy,recorder==nil else{return}
  place(44);copyButton.isHidden=false;copyButton.image=NSImage(systemSymbolName:"checkmark",accessibilityDescription:"Inserted")
  copyButton.contentTintColor = .labelColor;panel.orderFrontRegardless()
  let id=serial
  DispatchQueue.main.asyncAfter(deadline:.now()+0.27){
   guard self.serial==id else{return}
   NSAnimationContext.runAnimationGroup({ctx in ctx.duration=0.18;self.panel.animator().alphaValue=0}) {
    if self.serial==id {self.panel.orderOut(nil);self.panel.alphaValue=1}
   }
  }
 }
 func commandOnly(_ raw:String)->Bool{
  guard commands else{return false}
  let cmd=EditSpeech.command(raw)
  if cmd=="copy that" {if recent.isEmpty {show("Nothing to copy")}else{copyText(recent);show("Copied")};return true}
  guard ["scratch that","undo last dictation","capitalize that","make that a bullet list"].contains(cmd) else{return false}
  let undo=cmd=="scratch that" || cmd=="undo last dictation"
  guard let last=inserted,last.pid==target,NSWorkspace.shared.frontmostApplication?.processIdentifier==target,
   let f=focused(target),f==last.field,attribute(f,kAXSubroleAttribute) as? String != "AXSecureTextField",
   let cursor=selection(f),cursor.length==0,cursor.location==last.start+last.text.utf16.count,
   readSpan(f,last.start,last.text.utf16.count)==last.text else{show("Couldn’t verify the last insertion");return true}
  let core=last.text.trimmingCharacters(in:.whitespacesAndNewlines)
  let prefix=last.text.hasPrefix(" ") ? " ":""
  let result=undo ? "" : prefix+(cmd=="capitalize that" ? core.prefix(1).uppercased()+core.dropFirst():EditSpeech.bullets(core))
  var canEdit=DarwinBoolean(false)
  guard AXUIElementIsAttributeSettable(f,kAXSelectedTextAttribute as CFString,&canEdit) == .success,canEdit.boolValue else{show("This field can’t edit by voice");return true}
  var range=CFRange(location:last.start,length:last.text.utf16.count)
  guard let v=AXValueCreate(.cfRange,&range),AXUIElementSetAttributeValue(f,kAXSelectedTextRangeAttribute as CFString,v) == .success else{show("Text is locked");return true}
  guard attribute(f,kAXSelectedTextAttribute) as? String==last.text,AXUIElementSetAttributeValue(f,kAXSelectedTextAttribute as CFString,result as CFString) == .success else{
   var back=cursor;if let value=AXValueCreate(.cfRange,&back){AXUIElementSetAttributeValue(f,kAXSelectedTextRangeAttribute as CFString,value)}
   show("This field can’t edit by voice");return true
  }
  inserted=undo ? nil:InsertionRecord(pid:target,field:f,start:last.start,text:result)
  tail="";success();return true
 }
 var retryFolder:URL{URL(fileURLWithPath:dir,isDirectory:true).appendingPathComponent("Retry",isDirectory:true)}
 func pendingAudio()->[URL]{
  let files=(try? fm.contentsOfDirectory(at:retryFolder,includingPropertiesForKeys:[.contentModificationDateKey])) ?? []
  return files.filter{ url in
   guard url.pathExtension=="wav",url != activeFile else{return false}
   if let t=try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,Date().timeIntervalSince(t)>86400{try? fm.removeItem(at:url);return false}
   return true
  }.sorted{$0.lastPathComponent>$1.lastPathComponent}
 }
 func stash()->URL?{
  guard fm.fileExists(atPath:wav.path) else{return nil}
  do {
   try fm.createDirectory(at:retryFolder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
   let file=retryFolder.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString).wav")
   try fm.moveItem(at:wav,to:file);return file
  }catch{return nil}
 }
 func recoveryMenu(){
  let files=pendingAudio();guard !files.isEmpty else{return}
  let parent=menu.addItem(withTitle:"Recover audio (\(files.count))",action:nil,keyEquivalent:"")
  let list=NSMenu(title:"Recover audio");parent.submenu=list
  for url in files{
   let stamp=(try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? Date()
   let row=list.addItem(withTitle:"Retry "+stamp.formatted(date:.abbreviated,time:.standard),action:#selector(retryAudio(_:)),keyEquivalent:"")
   row.target=self;row.representedObject=url
  }
  list.addItem(.separator());list.addItem(withTitle:"Discard failed recordings…",action:#selector(discardFailed),keyEquivalent:"").target=self
 }
 @objc func discardFailed(){
  guard recorder==nil,!busy else{return}
  let a=NSAlert();a.messageText="Discard failed recordings?";a.informativeText="You won’t be able to retry these dictations.";a.addButton(withTitle:"Cancel");a.addButton(withTitle:"Discard")
  if a.runModal() == .alertSecondButtonReturn {for f in pendingAudio(){try? fm.removeItem(at:f)};buildMenu()}
 }
 @objc func retryAudio(_ row:NSMenuItem){
  guard let url=row.representedObject as? URL else{return}
  retry(url)
 }
 func retry(_ url:URL){
  guard recorder==nil,!busy,ready,pendingAudio().contains(url),let data=try? Data(contentsOf:url) else{show("Recording unavailable");return}
  busy=true;status("Retrying…");let delay=pauseDelay,sep=singleLine ? "\n":"\n\n"
  DispatchQueue.global().async{
   let raw=transcribe(runningWAV(data) ?? data,pause:delay,separator:sep)
   DispatchQueue.main.async{
    self.busy=false;self.status("Ready · Qwen 0.6B")
    guard let raw=raw,!raw.isEmpty else{self.show("Retry failed · Audio retained");return}
    let text=EditSpeech.process(removeFillers(raw),vocab:self.vocabulary(),smart:self.smart,mode:self.mode,style:.plain,cleanup:self.cleanup,commands:false).0
    guard !text.isEmpty else{return}
    self.audioTime=Double(data.count)/32000;self.duration=self.audioTime
    self.remember(text,original:raw,timing:"Recovered from audio",review:"AI skipped");if self.savedOK{try? fm.removeItem(at:url)}
    self.buildMenu();self.copyText(text);self.show("Recovered and copied")
   }
  }
 }
}
