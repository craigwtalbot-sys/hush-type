import Cocoa
import QuartzCore
import AVFoundation
import ApplicationServices

let fm = FileManager.default
let base = NSHomeDirectory()+"/Library/Application Support/app.enjoy.desktop/dictation-models/qwen3-asr-0.6b/"
let dir = NSHomeDirectory()+"/Library/Caches/local.craigtalbot.QwenDictation"
let socket = dir+"/q.sock"
let wav = URL(fileURLWithPath:dir+"/input.wav")
func run(_ path:String,_ args:[String],_ data:Data? = nil)->Data? {
 let p=Process(), output=Pipe(), input=Pipe()
 p.executableURL=URL(fileURLWithPath:path); p.arguments=args; p.standardOutput=output
 p.standardError=FileHandle.nullDevice
 if data != nil {p.standardInput=input}
 do {try p.run()
 if let data=data {try input.fileHandleForWriting.write(contentsOf:data);try input.fileHandleForWriting.close()}
 let r=output.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
 return p.terminationStatus==0 ? r:nil
 }catch{return nil}
}
func changeFn(_ on:Bool){
 let prefs=UserDefaults.standard
 if on && prefs.bool(forKey:"mapped"){return}
 if !on && !prefs.bool(forKey:"mapped"){return}
 let state=on ? "false":"true"
 let item="<dict><key>enabled</key><"+state+"/><key>value</key><dict><key>parameters</key><array><integer>8388608</integer><integer>4286578687</integer></array><key>type</key><string>modifier</string></dict></dict>"
 _=run("/usr/bin/defaults",["write","com.apple.symbolichotkeys","AppleSymbolicHotKeys","-dict-add","164",item])
 _=run("/usr/bin/defaults",["write","com.apple.HIToolbox","AppleFnUsageType","-int",on ? "0":"3"])
 prefs.set(on,forKey:"mapped")
 _=run("/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings",["-u"])
}
func request(_ bytes:Data)->String? {
 let audio:[String:Any]=["type":"input_audio","input_audio":["format":"wav","data":bytes.base64EncodedString()]]
 let messages:[[String:Any]]=[["role":"system","content":""],["role":"user","content":[audio]]]
 let body:[String:Any]=["messages":messages,"temperature":0,"max_tokens":1536,"cache_prompt":false]
 guard let json=try? JSONSerialization.data(withJSONObject:body),
 let out=run("/usr/bin/curl",["-q","--noproxy","*","-fsS","--max-time","60","--unix-socket",socket,"http://localhost/v1/chat/completions","-H","Content-Type: application/json","--data-binary","@-"],json),
 let result=try? JSONSerialization.jsonObject(with:out) as? [String:Any],
 let choices=result["choices"] as? [[String:Any]],let msg=choices.first?["message"] as? [String:String],
 let content=msg["content"] else{return nil}
 let text=content.components(separatedBy:"<asr_text>").last ?? ""
 if text.hasPrefix("language ") && !content.contains("<asr_text>"){return ""}
 return text.trimmingCharacters(in:.whitespacesAndNewlines)
}
func removeFillers(_ input:String)->String{
 let text=input.replacingOccurrences(of:#"(?i)\b(?:um+|uh+)\b[, ]*"#,with:"",options:.regularExpression)
 return text.trimmingCharacters(in:.whitespacesAndNewlines)
}
// The recorder produces little-endian mono PCM at 16 kHz. Skip metadata chunks.
func chunks(_ wav:Data, pause:Double,quietEnd:Bool=false)->[Data] {
 guard pause>0,wav.count>44,wav.prefix(4)==Data("RIFF".utf8) else{return [wav]}
 func word(_ i:Int)->Int {Int(wav[i]) | (Int(wav[i+1])<<8)}
 var i=12, pcm=false, start=0, size=0
 while i+8<=wav.count {
  let code=String(decoding:wav[i..<i+4],as:UTF8.self)
  let n=word(i+4)+65536*word(i+6);i+=8
  guard i+n<=wav.count else{return [wav]}
  if code=="fmt " && n>=16 {pcm=word(i)==1 && word(i+2)==1 && word(i+4)==16000 && word(i+14)==16}
  if code=="data"{start=i;size=n;break}
  i+=n+n%2
 }
 guard pcm,size>Int((quietEnd ? min(pause,1.0):pause)*32000) else{return [wav]}
 let frame=640
 var power=[Double]()
 wav.withUnsafeBytes{ (raw:UnsafeRawBufferPointer) in
  for offset in stride(from:start,through:start+size-frame,by:frame){
   var sum=0.0
   for j in stride(from:offset,to:offset+frame,by:2){
    let v=Double(raw.loadUnaligned(fromByteOffset:j,as:Int16.self))
    sum+=v*v
   }
   power.append(10*log10(1+sum/320)-90.31)
  }
 }
 let sorted=power.sorted()
 guard !sorted.isEmpty else{return [wav]}
 let gate=max(-61.0,min(-34.0,sorted[sorted.count*9/10]-10,sorted[sorted.count/8]+10))
 let minGap=Int((pause*50).rounded())
 var last:Int?,run=0,ranges=[Range<Int>](),begin=0
 for n in power.indices {
  run=power[n]>gate ? run+1 : 0
  if run<3 {continue}
  let onset=n-run+1
  if run==3,let end=last,onset-end-1>=minGap {
   ranges.append(begin..<min(size,(end+13)*frame))
   begin=max(0,(onset-12)*frame)
  }
  last=n
 }
 // A preview may close a quiet tail early. The empty remainder is dropped
 // by preview. Final recognition still validates every byte of each segment.
 if quietEnd,let end=last,power.count-end-1>=min(minGap,50),power.count>end+13 {
  ranges.append(begin..<(end+13)*frame)
  ranges.append(size..<size)
 }else{
  guard !ranges.isEmpty else{return [wav]}
  ranges.append(begin..<size)
 }
 return ranges.map{r in
  if r.isEmpty {return Data()}
  var result=Data()
  func append(_ x:Int){var v=UInt32(x).littleEndian;withUnsafeBytes(of:&v){result.append(contentsOf:$0)}}
  result.append(contentsOf:"RIFF".utf8);append(36+r.count);result.append(contentsOf:"WAVEfmt ".utf8)
  append(16);append(65537);append(16000);append(32000);append(1048578)
  result.append(contentsOf:"data".utf8);append(r.count)
  result.append(wav[(start+r.lowerBound)..<(start+r.upperBound)])
  return result
 }
}
func transcribe(_ audio:Data,pause:Double,separator:String)->String?{
 let segments=chunks(audio,pause:pause)
 guard segments.count>1 else{return request(audio)}
 var result=[String]()
 for segment in segments {
  guard let text=request(segment), !text.isEmpty else{return request(audio)}
  result.append(text)
 }
 return result.joined(separator:separator)
}
struct Vocabulary {
 let lookup:[String:String]
 let matcher:NSRegularExpression?
 let proper:Set<String>
 init(_ file:String){
  var table=[String:String](),words=Set<String>()
  for line in file.components(separatedBy:.newlines) {
   let items=line.components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}
   guard let term=items.first,!term.hasPrefix("#"),term.count<=128 else{continue}
   if let first=term.split(separator:" ").first {words.insert(first.lowercased())}
   for item in items where item.count<=128 {table[item.lowercased()]=term}
  }
  // Propagate spelling fixes to aliases that previously yielded the old spelling.
  for (alias,term) in table {
   if let canonical=table[term.lowercased()], canonical != term {table[alias]=canonical}
  }
  lookup=table;proper=words
  let aliases=table.keys.sorted{$0.count>$1.count}.map{NSRegularExpression.escapedPattern(for:$0)}.joined(separator:"|")
  matcher=aliases.isEmpty ? nil:try? NSRegularExpression(pattern:#"(?i)(?:https?://|www\.)\S+|\S+@\S+|\x60[^\x60\n]*\x60|(?<![\p{L}\p{N}_/@])(?:"# + aliases + #")(?![\p{L}\p{N}_/@])"#)
 }
 func apply(_ input:String)->String {
  guard let matcher=matcher else{return input}
  let s=NSMutableString(string:input)
  for hit in matcher.matches(in:input,range:NSRange(location:0,length:s.length)).reversed(){
   if let word=lookup[s.substring(with:hit.range).lowercased()]{s.replaceCharacters(in:hit.range,with:word)}
  }
  return s as String
 }
}
func revise(_ raw:String,_ vocab:Vocabulary)->String {
 let lower=raw.lowercased()
 guard ["actually","i mean","make that","sorry","scratch that"].contains(where:lower.contains) else{return raw}
 var s=raw
 let days="Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday|today|tomorrow|yesterday"
 let months="January|February|March|April|May|June|July|August|September|October|November|December"
 let number=#"(?:\d+(?::\d\d)?(?:\.\d+)?|zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred)(?:[ ]?(?:am|pm|a\.m\.|p\.m\.|%))?"#
 let cue=#"[ \t]*[,.;!?—–-]?[ \t]+(?:no,? +(?:actually|make that|I mean)|actually|I mean|sorry,? +(?:I meant|make that)|make that|scratch that|no,? +sorry)[,.:—–-]*[ \t]+"#
 let names=Set(vocab.lookup.values).sorted{$0.count>$1.count}.map{NSRegularExpression.escapedPattern(for:$0)}.joined(separator:"|")
 var categories=[days,months,number,"red|orange|yellow|green|blue|purple|pink|black|white|gray|grey","morning|afternoon|evening|night"]
 if !names.isEmpty {categories.append(names)}
 for kind in categories {
  let pattern = #"(?i)(?<![\w:])(?:"# + kind + #")(?!\w)"# + cue + "(" + kind + #")(?![\w:])"#
  for _ in 0..<3 {
   let result=s.replacingOccurrences(of:pattern,with:"$1",options:.regularExpression)
   if result==s {break};s=result
  }
 }
 // Only treat a standalone restart cue as an instruction within this recording.
 let pattern = #"(?i)(^|[.!?]\s+)[^.!?\n]+?[,.!?—–-]?\s+scratch that[,.!—–-]+\s+(?=\p{L})"#
 s=s.replacingOccurrences(of:pattern,with:"$1",options:.regularExpression)
 if s != raw,let first=s.first,first.isLowercase,raw.first?.isUppercase==true {s=first.uppercased()+s.dropFirst()}
 return s
}
func openThought(_ text:String)->Bool {
 if text.hasSuffix("...") || text.hasSuffix("…") || text.hasSuffix(",") || text.hasSuffix("—"){return true}
 if text.hasSuffix("!") || text.hasSuffix("?"){return false}
 return text.range(of:#"(?i)\b(?:a|an|the|and|or|but|because|if|when|while|although|unless|whether|such as|to|of|for|from|with|into|onto|including|instead of|based on|so that|which|that the|something like|is like|like|is that|would be|going to|trying to|need to|want to|we could|I was thinking|I wanted|in order to|in the|as soon as|what I mean is|where we|where I|could you|can you|let me|it would|we should|I think that)[.]?$"#,options:.regularExpression) != nil
}
func continued(_ text:String,_ vocab:Vocabulary)->String {
 let word=String(text.prefix(while:{$0.isLetter || $0=="’" || $0=="'"}))
 guard let c=word.first,c.isUppercase,word.dropFirst().allSatisfy({!$0.isUppercase}),
 !vocab.proper.contains(word.lowercased()),
 !["I","I'm","I'll","I've","I'd","I’m","I’ll","I’ve","I’d","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday","January","February","March","April","May","June","July","August","September","October","November","December","Google","Claude","California","Apple","Gemini","Slack"].contains(word)
 else{return text}
 return c.lowercased()+text.dropFirst()
}
func formatSpeech(_ raw:String,_ vocab:Vocabulary,smart:Bool,mode:Int)->(String,Bool){
 let lines=raw.components(separatedBy:"\n")
 var result="",pending=0,open=false
 for line in lines {
  defer {pending+=1}
  var part=line.trimmingCharacters(in:.whitespacesAndNewlines)
  guard !part.isEmpty else{continue}
  part=vocab.apply(part)
  if smart {part=revise(part,vocab)}
  if open {part=continued(part,vocab)}
  if !result.isEmpty {result+=open ? " ":String(repeating:"\n",count:pending)}
  pending=0
  open=mode != 0 && openThought(part)
  if open || (mode==2 && part.hasSuffix(".") && !part.hasSuffix("...")) {
   if part.range(of:#"(?i)\b(?:[a-z]\.){2,}$"#,options:.regularExpression)==nil {
    part=part.replacingOccurrences(of:#"[.…]+$"#,with:"",options:.regularExpression)
   }
  }
  result+=part
 }
 return (result,open || (mode==2 && !result.hasSuffix("?") && !result.hasSuffix("!")))
}
func matchesTail(_ field:AXUIElement?,_ tail:String)->Bool{
 guard let field=field,let r=selection(field) else{return true}
 let n=tail.utf16.count
 guard r.length==0,r.location>=n,n>0 else{return false}
 var span=CFRange(location:r.location-n,length:n)
 var out:CFTypeRef?
 if let val=AXValueCreate(.cfRange,&span),AXUIElementCopyParameterizedAttributeValue(field,kAXStringForRangeParameterizedAttribute as CFString,val,&out) == .success,let s=out as? String {return s==tail}
 if let s=attribute(field,kAXValueAttribute) as? String,(s as NSString).length>=r.location {return (s as NSString).substring(with:NSRange(location:r.location-n,length:n))==tail}
 return true
}

func withSpace(_ text:String,previous:Character?)->String{
 guard let c=previous,!c.isWhitespace,let first=text.first,!first.isWhitespace else{return text}
 return " "+text
}
func insertion(_ text:String,_ field:AXUIElement?,_ range:CFRange?,_ continuation:Bool)->String{
 guard let field=field else{return text}
 guard let r=range else{return continuation ? withSpace(text,previous:"x"):text}
 guard r.location>0 else{return text}
 var span=CFRange(location:r.location-1,length:1)
 var out:CFTypeRef?
 if let value=AXValueCreate(.cfRange,&span),
  AXUIElementCopyParameterizedAttributeValue(field,kAXStringForRangeParameterizedAttribute as CFString,value,&out) == .success,
  let previous=out as? String,!previous.isEmpty {return withSpace(text,previous:previous.last)}
 if let value=attribute(field,kAXValueAttribute) as? String {
  let u=value as NSString
  if u.length>=r.location {return withSpace(text,previous:u.substring(with:NSRange(location:r.location-1,length:1)).last)}
 }
 return withSpace(text,previous:"x")
}
if CommandLine.arguments.count>2 && CommandLine.arguments[1]=="--test" {
 print(transcribe(try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])),pause:3,separator:"\n\n") ?? "failed");exit(0)
}
final class GlassEdge:NSView {
 override func hitTest(_ point:NSPoint)->NSView? {nil}
 override func draw(_ rect:NSRect){
  for (inset,color) in [(CGFloat(0.4),NSColor.black.withAlphaComponent(0.16)),(CGFloat(1.1),NSColor.white.withAlphaComponent(0.32))] {
   let box=bounds.insetBy(dx:inset,dy:inset)
   let path=NSBezierPath(roundedRect:box,xRadius:box.height/2,yRadius:box.height/2)
   path.lineWidth=0.7;color.setStroke();path.stroke()
  }
 }
}
final class CopyButton:NSButton {
 override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
}
final class Wave:NSView {
 var processing=false,breakMark=false
 var levels=[CGFloat](repeating:0,count:29)
 var phase:CGFloat=0
 func reset(){processing=false;breakMark=false;levels=Array(repeating:0,count:29);phase=0;needsDisplay=true}
 func update(_ db:Float){
  let strength=CGFloat(max(0,min(1,(db+56)/44)))
  phase += 0.095+strength*0.16
  for i in levels.indices {
   let k=CGFloat(abs(i-14))
   let envelope=0.27+0.73*cos(k*0.107)
   let pulse=0.72+0.18*cos(phase*(1+k.truncatingRemainder(dividingBy:4)*0.2)+k*1.91)+0.10*cos(phase*1.8+k*3.2)
   let next=strength*strength*envelope*pulse
   levels[i]+=(next-levels[i])*(next>levels[i] ? 0.78:0.27)
  }
  needsDisplay=true
 }
 override func draw(_ rect:NSRect){
  NSGraphicsContext.saveGraphicsState()
  let shadow=NSShadow()
  shadow.shadowColor=NSColor.windowBackgroundColor.withAlphaComponent(0.75)
  shadow.shadowOffset = .zero;shadow.shadowBlurRadius=1.2;shadow.set()
  let bars=NSBezierPath()
  for (i,x) in levels.enumerated(){

   let t=CGFloat(ProcessInfo.processInfo.systemUptime)
   let h=processing ? 2.4+6*pow(max(0,cos(CGFloat(i)*0.21-t*6.4)),4):2.6+26*x

   let box=NSRect(x:bounds.midX+CGFloat(i-14)*4.5-1.3,y:bounds.midY-h/2,width:2.6,height:h)
   bars.appendRoundedRect(box,xRadius:1.3,yRadius:1.3)
  }
  NSColor.labelColor.withAlphaComponent(0.76).setFill()
  bars.fill()
  if breakMark && !processing{
   NSColor.labelColor.withAlphaComponent(0.82).setFill()
   for j in 0..<2 {NSBezierPath(roundedRect:NSRect(x:bounds.midX-6,y:7+CGFloat(j)*3,width:j==0 ? 8:12,height:1.4),xRadius:0.7,yRadius:0.7).fill()}
  }
  NSGraphicsContext.restoreGraphicsState()
 }
}
func focused(_ pid:pid_t)->AXUIElement? {
 let app=AXUIElementCreateApplication(pid)
 AXUIElementSetMessagingTimeout(app,0.12)
 var obj:CFTypeRef?
 guard AXUIElementCopyAttributeValue(app,kAXFocusedUIElementAttribute as CFString,&obj) == .success,let obj=obj,CFGetTypeID(obj)==AXUIElementGetTypeID() else{return nil}
 let field=obj as! AXUIElement
 AXUIElementSetMessagingTimeout(field,0.12)
 return field
}
func attribute(_ field:AXUIElement,_ name:String)->CFTypeRef?{
 var obj:CFTypeRef?
 guard AXUIElementCopyAttributeValue(field,name as CFString,&obj) == .success else{return nil}
 return obj
}
func selection(_ field:AXUIElement)->CFRange?{
 guard let obj=attribute(field,kAXSelectedTextRangeAttribute),CFGetTypeID(obj)==AXValueGetTypeID() else{return nil}
 var range=CFRange()
 guard AXValueGetValue(obj as! AXValue,.cfRange,&range) && range.location>=0 else{return nil}
 return range
}
func landed(_ field:AXUIElement?,_ before:CFRange?,_ text:String)->Bool{
 guard let field=field,let now=selection(field),now.length==0 else{return false}
 let count=text.utf16.count
 if let before=before,now.location != before.location+count {return false}
 guard now.location>=count else{return false}
 var span=CFRange(location:now.location-count,length:count)
 guard let range=AXValueCreate(.cfRange,&span) else{return false}
 var obj:CFTypeRef?
 let result=AXUIElementCopyParameterizedAttributeValue(field,kAXStringForRangeParameterizedAttribute as CFString,range,&obj)
 if result == .success,let actual=obj as? String {return actual==text}
 return before != nil && now.location==before!.location+count
}

// Compare only the verified insertion. Require the surrounding text to stay intact.
struct Correction:Equatable {
 let from:String
 let to:String
 var rule:String {from.lowercased()==to.lowercased() ? to : to+" | "+from}
 static let tokens=try! NSRegularExpression(pattern:#"[\p{L}\p{M}]+(?:[’'-][\p{L}\p{M}]+)*"#)
 static let skip=Set("the and but you they him her she his its our your their not are was were has have had will can could should may might would must shall want need like with that this what for from into when why how then than now new one two three four five six seven eight nine ten today yesterday tomorrow yes monday tuesday wednesday thursday friday saturday sunday good bad first last more less never always before after here there very all who whom which them".split(separator:" ").map(String.init))
 static func normalized(_ s:String)->String{s.lowercased().filter{$0.isLetter}}
 static func distance(_ a:String,_ b:String)->Int {
  let aa=Array(a),bb=Array(b)
  var d=Array(0...bb.count)
  for (i,x) in aa.enumerated(){
   var next=[i+1]
   for (j,y) in bb.enumerated(){next.append(min(next[j]+1,d[j+1]+1,d[j]+(x==y ? 0:1)))}
   d=next
  }
  return d.last!
 }
 static func find(_ old:String,_ changed:String)->Correction?{
  guard old != changed,!old.isEmpty,!changed.isEmpty,abs(old.utf16.count-changed.utf16.count)<=28 else{return nil}
  let a=old as NSString,b=changed as NSString
  func parts(_ t:NSString)->[NSRange]{tokens.matches(in:t as String,range:NSRange(location:0,length:t.length)).map{$0.range}}
  let x=parts(a),y=parts(b)
  var l=0,r=0
  while l<min(x.count,y.count),a.substring(with:x[l])==b.substring(with:y[l]) {l+=1}
  while l+r<min(x.count,y.count),a.substring(with:x[x.count-r-1])==b.substring(with:y[y.count-r-1]){r+=1}
  let m=x.count-l-r,n=y.count-l-r
  guard (1...3).contains(m),(1...3).contains(n),min(m,n)==1 else{return nil}
  let p=x[l].location,q=y[l].location,end=NSMaxRange(x[x.count-r-1]),stop=NSMaxRange(y[y.count-r-1])
  guard p==q,a.substring(to:p)==b.substring(to:q),a.substring(from:end)==b.substring(from:stop) else{return nil}
  let left=a.substring(to:p),right=a.substring(from:end)
  let unsafe=CharacterSet(charactersIn:"@/\\#_=~|$%&+0123456789")
  guard left.last?.unicodeScalars.contains(where:unsafe.contains) != true,right.first?.unicodeScalars.contains(where:unsafe.contains) != true,
        !left.hasSuffix("."),!right.hasPrefix(".") || right.count==1 || right.dropFirst().first?.isWhitespace==true,
        !(left.split(whereSeparator:{$0.isWhitespace}).last.map({$0.contains("://") && left.last?.isWhitespace != true}) ?? false) else{return nil}
  let from=a.substring(with:NSRange(location:p,length:end-p)),to=b.substring(with:NSRange(location:q,length:stop-q))
  guard [from,to].allSatisfy({$0.count<=36 && $0.range(of:#"^[\p{L}\p{M}’' -]+$"#,options:.regularExpression) != nil}) else{return nil}
  let u=normalized(from),v=normalized(to)
  guard min(u.count,v.count)>=3,!skip.contains(u),!skip.contains(v) else{return nil}
  if u != v {
   for suffix in ["s","es","ed","ing","ly","er","ers","d","e","y"] {
    if u+suffix==v || v+suffix==u {
     if !((from.first?.isUppercase==true || to.first?.isUppercase==true) && ["e","y"].contains(suffix)){return nil}
    }
   }
   if from.contains("’") || from.contains("'") || to.contains("’") || to.contains("'"){return nil}
  }
  if u==v {
   if from.lowercased()==to.lowercased() && from.dropFirst()==to.dropFirst() && (to==to.lowercased() || l==0){return nil}
  }else{
   guard !u.hasPrefix(v) || u.count-v.count<=2, !v.hasPrefix(u) || v.count-u.count<=2 else{return nil}
   let names=from.first?.isUppercase==true && to.first?.isUppercase==true && (l+r>0 || u.first==v.first)
   let limit=min(4,max(1,max(u.count,v.count)/3))
   let edit=distance(u,v)
   guard edit<=limit || (names && edit<=max(2,min(5,max(u.count,v.count)/2))) || (u.first==v.first && u.last==v.last && edit<=2) else{return nil}
   if min(u.count,v.count)<=3 && !names {return nil}
  }
  return Correction(from:from,to:to)
 }
}
func fieldLength(_ field:AXUIElement)->Int? {
 (attribute(field,kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue
}
func readSpan(_ field:AXUIElement,_ offset:Int,_ count:Int)->String?{
 guard count>0,offset>=0,count<=8192 else{return nil}
 var span=CFRange(location:offset,length:count)
 guard let value=AXValueCreate(.cfRange,&span) else{return nil}
 var result:CFTypeRef?
 guard AXUIElementCopyParameterizedAttributeValue(field,kAXStringForRangeParameterizedAttribute as CFString,value,&result) == .success,let text=result as? String,text.utf16.count==count else{return nil}
 return text
}
struct Watch {
 let field:AXUIElement
 let pid:pid_t
 let offset:Int
 var length:Int
 var source:String
 var pending:String?
 var since:TimeInterval=0
 let until:TimeInterval
}

class Helper:NSObject, NSApplicationDelegate, AVAudioRecorderDelegate, @unchecked Sendable {
 let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
 let menu=NSMenu(), label=NSMenuItem()
 var server:Process?, recorder:AVAudioRecorder?, monitor:Any?, ready=false, busy=false, down=false, asked=false
 var startTime=0.0, target:pid_t=0, recent="", chord=false
 var panel=NSPanel(contentRect:NSRect(x:0,y:0,width:282,height:40),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
 let info=NSTextField(labelWithString:"")
 var activeFile:URL?
 var restartAfter=Date.distantPast
 var studio:NSWindow?
 func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {dashboard();return true}
 var inserted:InsertionRecord?
 var activity=Activity()
 var primed:AVAudioRecorder?
 var live=LivePass()
 var historyEdit:Task<Void,Never>?
 var historyRevision=0
 var reviewing:Date?
 var audioTime=0.0
 var resolvedStyle=Style.plain
 var cachedVocab:Vocabulary?
 var cachedSource=""
 var serial=0
 let diffusion=NSVisualEffectView(frame:NSRect(x:0,y:0,width:282,height:40))
 let edge=GlassEdge(frame:NSRect(x:0,y:0,width:282,height:40))
 let backdrop=NSGlassEffectView(frame:NSRect(x:0,y:0,width:282,height:40))
 let wave=Wave(frame:NSRect(x:0,y:0,width:154,height:40))
 let copyButton=CopyButton(frame:NSRect(x:0,y:0,width:44,height:40))
 var meter:Timer?
 var version=0
 func place(_ width:CGFloat){
  serial+=1;meter?.invalidate();meter=nil
  info.isHidden=true;wave.isHidden=true;copyButton.isHidden=true
  // Only the glass fades. The waveform is an independent, system-colored layer.
  panel.alphaValue=1
  diffusion.alphaValue=(prefs.object(forKey:"frost") as? Double) ?? 0.42
  let clearHUD=width==154 || width==44
  edge.isHidden = !clearHUD
  diffusion.isHidden = !clearHUD
  if clearHUD {
   let size=NSSize(width:width,height:40)
   diffusion.maskImage=NSImage(size:size,flipped:false){ rect in
    NSColor.white.setFill()
    NSBezierPath(roundedRect:rect.insetBy(dx:0.5,dy:0.5),xRadius:19.5,yRadius:19.5).fill()
    return true
   }
  }
  backdrop.alphaValue=clearHUD ? ((prefs.object(forKey:"glass") as? Double) ?? 0.22):1
  backdrop.style=clearHUD ? .clear:.regular
  backdrop.appearance=clearHUD ? nil:NSAppearance(named:.darkAqua)
  panel.hasShadow=false
  panel.ignoresMouseEvents=true
  let mouse=NSEvent.mouseLocation
  if let f=(NSScreen.screens.first{$0.frame.contains(mouse)} ?? NSScreen.main)?.visibleFrame {
   panel.setFrame(NSRect(x:f.midX-width/2,y:f.minY+36,width:width,height:40),display:true)
  }
 }
 func dismissAfter(_ seconds:Double){
  let current=serial
  DispatchQueue.main.asyncAfter(deadline:.now()+seconds){if self.serial==current{self.panel.orderOut(nil)}}
 }
 func show(_ s:String){
  place(282);info.stringValue=s;info.isHidden=false;panel.orderFrontRegardless();dismissAfter(2)
 }
 func listen(){
  place(154);wave.reset();wave.isHidden=false
  panel.orderFrontRegardless();animateIn()
  let t=Timer(timeInterval:1.0/40,repeats:true){[weak self] _ in
   guard let self=self,let r=self.recorder else{return}
   r.updateMeters();let power=max(r.averagePower(forChannel:0),r.peakPower(forChannel:0)-8)
   self.wave.update(power+Float(self.boost));self.liveTick(r,power)
  }
  meter=t;RunLoop.main.add(t,forMode:.common)
 }
 func endWave(){
  serial+=1;let token=serial;meter?.invalidate();meter=nil
  guard motion && panel.isVisible && !wave.isHidden else{panel.orderOut(nil);return}
  let animation=CABasicAnimation(keyPath:"transform.scale")
  animation.fromValue=1;animation.toValue=0.82;animation.duration=0.13
  panel.contentView?.layer?.add(animation,forKey:"collapse")
  NSAnimationContext.runAnimationGroup({ c in c.duration=0.12;panel.animator().alphaValue=0 }) {
   if token==self.serial {self.panel.orderOut(nil);self.panel.alphaValue=1}
  }
 }
 func recover(){
  guard !recent.isEmpty,recorder==nil,!busy else{return}
  place(44);copyButton.isHidden=false;panel.ignoresMouseEvents=false
  copyButton.image=NSImage(systemSymbolName:"doc.on.doc",accessibilityDescription:"Copy last transcript")
  copyButton.toolTip="Copy last transcript";copyButton.contentTintColor = NSColor.labelColor.withAlphaComponent(0.86)
  panel.orderFrontRegardless();dismissAfter(25)
 }
 @objc func copyIcon(){
  copyText(recent)
  copyButton.image=NSImage(systemSymbolName:"checkmark",accessibilityDescription:"Copied")
  copyButton.contentTintColor = .systemMint;copyButton.toolTip="Copied";dismissAfter(0.8)
 }
 func status(_ s:String,_ icon:String="waveform"){
  label.title="Hush Type · "+s;item.button?.image=NSImage(systemSymbolName:icon,accessibilityDescription:s);item.button?.toolTip="Hush Type 2.3 · "+s
  try? s.write(toFile:dir+"/status",atomically:true,encoding:.utf8)
 }
 func applicationDidFinishLaunching(_ note:Notification){
  try? fm.createDirectory(atPath:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
  if let n=try? fm.attributesOfItem(atPath:wav.path)[.size] as? Int,n>6400 {_=stash()}else{try? fm.removeItem(at:wav)}
  panel.level = .floating;panel.isOpaque=false;panel.backgroundColor = .clear;panel.ignoresMouseEvents=true
  panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];panel.hidesOnDeactivate=false
  info.frame=NSRect(x:0,y:0,width:282,height:40);info.alignment = .center;info.font = .systemFont(ofSize:14,weight:.medium);info.textColor = .white
  let v=NSView(frame:info.frame)
  // Blur the desktop underneath the glass independently of the waveform and rim.
  diffusion.autoresizingMask=[.width,.height]
  diffusion.blendingMode = .behindWindow
  diffusion.material = .hudWindow
  diffusion.state = .active
  diffusion.alphaValue=0.42
  diffusion.isHidden=true
  v.addSubview(diffusion)
  backdrop.autoresizingMask=[.width,.height];backdrop.cornerRadius=20
  backdrop.style = .clear;backdrop.tintColor=nil
  backdrop.contentView=NSView(frame:info.frame)
  v.addSubview(backdrop);edge.autoresizingMask=[.width,.height];v.addSubview(edge);panel.hasShadow=false
  info.frame=NSRect(x:2,y:10,width:278,height:20);v.addSubview(info);v.addSubview(wave)
  copyButton.isBordered=false;copyButton.title="";copyButton.imagePosition = .imageOnly
  copyButton.target=self;copyButton.action=#selector(copyIcon);copyButton.isHidden=true
  copyButton.setAccessibilityLabel("Copy last transcript")
  v.addSubview(copyButton);v.wantsLayer=true;panel.contentView=v
  if !prefs.bool(forKey:"pauseV12"){prefs.set(3.0,forKey:"pauseDelay");prefs.set(true,forKey:"pauseV12")}
  ensureDictionary();prepareCue();loadHistory();loadActivity();_=vocabulary()
  Timer.scheduledTimer(withTimeInterval:300,repeats:true){_ in if !self.busy {self.buildMenu()}}
  item.menu=menu;status("Loading Qwen…")
  NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(cancel),name:NSWorkspace.willSleepNotification,object:nil)
  NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(cancel),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
  startServer()
  AVCaptureDevice.requestAccess(for:.audio){_ in DispatchQueue.main.async{self.check()}}
  Timer.scheduledTimer(withTimeInterval:2,repeats:true){_ in self.check()}
 }
 @objc func mic(){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)}
 @objc func access(){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)}
 @objc func quit(){NSApp.terminate(nil)}
 let finishCue=NSSound(contentsOfFile:"/System/Library/Sounds/Pop.aiff",byReference:false)
 var finishEnabled:Bool{!prefs.bool(forKey:"muteFinish")}
 @objc func toggleFinish(){
  prefs.set(finishEnabled,forKey:"muteFinish");buildMenu()
  if finishEnabled && recorder==nil {playFinish()}else{finishCue?.stop()}
 }
 func playFinish(){
  guard finishEnabled,let sound=finishCue else{return}
  if sound.isPlaying{sound.stop()}
  sound.volume=0.15;sound.currentTime=0;sound.play()
 }
 let soundNames=["Off","Tink","Pop","Glass"]
 var cue:NSSound?
 var soundIndex:Int{
  let index=prefs.object(forKey:"startSound") as? Int ?? 1
  return soundNames.indices.contains(index) ? index:1
 }
 func prepareCue(){
  cue?.stop();cue=nil
  guard soundIndex>0 else{return}
  let file="/System/Library/Sounds/"+soundNames[soundIndex]+".aiff"
  cue=NSSound(contentsOfFile:file,byReference:false)
  cue?.volume=0.30
 }
 @objc func chooseSound(_ sender:NSMenuItem){
  guard soundNames.indices.contains(sender.tag) else{return}
  prefs.set(sender.tag,forKey:"startSound");prepareCue();buildMenu()
  if recorder==nil {playCue()}
 }
 func playCue(){
  guard let cue=cue else{return}
  if cue.isPlaying{cue.stop()}
  cue.currentTime=0
  cue.play()
 }

 var learning:Bool{!prefs.bool(forKey:"disableLearning")}
 var watch:Watch?
 var poll:Timer?
 let learnedMarker="# Learned from edits"
 func stopLearning(){poll?.invalidate();poll=nil;watch=nil}
 @objc func switchLearning(){
  prefs.set(learning,forKey:"disableLearning")
  stopLearning();buildMenu()
 }
 func updateFile(_ value:String) throws{
  try Data(value.utf8).write(to:dictionaryURL,options:.atomic)
  try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:dictionaryURL.path)
 }
 // A new Mac has no dictionary yet. Saving and learning both need the file to exist.
 func ensureDictionary(){
  guard !fm.fileExists(atPath:dictionaryURL.path) else{return}
  try? fm.createDirectory(at:store,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
  try? updateFile("# Preferred spelling first. Separate variants with |.\n")
 }
 func undoRange(_ value:String)->Range<String.Index>?{
  guard let header=value.range(of:learnedMarker+"\n",options:.backwards) else{return nil}
  let rest=value[header.upperBound...]
  let line=String(rest.prefix(while:{$0 != "\n"}))
  guard !line.isEmpty,!line.hasPrefix("#"),line.count<128 else{return nil}
  let end=value.index(header.upperBound,offsetBy:line.count)
  return header.lowerBound..<(end==value.endIndex ? end:value.index(after:end))
 }
 @objc func undoLearning(){
  stopLearning()
  do{
   var file=try String(contentsOf:dictionaryURL,encoding:.utf8)
   guard let r=undoRange(file) else{buildMenu();return}
   file.removeSubrange(r);try updateFile(file);buildMenu()
  }catch{show("Couldn’t update dictionary")}
 }
 func learn(_ c:Correction){
  do{
   var file=try String(contentsOf:dictionaryURL,encoding:.utf8)
   guard Vocabulary(file).apply(c.from) != c.to else{return}
   if !file.hasSuffix("\n"){file+="\n"}
   file+=learnedMarker+"\n"+c.rule+"\n"
   try updateFile(file);buildMenu()
   item.button?.toolTip="Learned \(c.from) → \(c.to)"
  }catch{show("Couldn’t save correction")}
 }
 func startLearning(_ field:AXUIElement?,_ before:CFRange?,_ pasted:String){
  stopLearning()
  guard learning,let f=field,let start=before?.location,let length=fieldLength(f),
    NSWorkspace.shared.frontmostApplication?.processIdentifier==target,focused(target)==f,
    attribute(f,kAXSubroleAttribute) as? String != "AXSecureTextField",
    readSpan(f,start,pasted.utf16.count)==pasted else{return}
  watch=Watch(field:f,pid:target,offset:start,length:length,source:pasted,until:ProcessInfo.processInfo.systemUptime+120)
  poll=Timer.scheduledTimer(withTimeInterval:0.5,repeats:true){[weak self] _ in self?.sampleEdit()}
  poll?.tolerance=0.08
 }
 func sampleEdit(){
  let now=ProcessInfo.processInfo.systemUptime
  guard var w=watch,learning,now<w.until,recorder==nil,!busy,
   NSWorkspace.shared.frontmostApplication?.processIdentifier==w.pid,
   focused(w.pid)==w.field,attribute(w.field,kAXSubroleAttribute) as? String != "AXSecureTextField",
   let length=fieldLength(w.field),let caret=selection(w.field) else{stopLearning();return}
  let count=w.source.utf16.count+length-w.length
  guard count>=0,abs(length-w.length)<=28,caret.location>=w.offset,
        caret.location+caret.length<=w.offset+count else{stopLearning();return}
  guard caret.length==0,count>0 else{watch?.pending=nil;return}
  guard let changed=readSpan(w.field,w.offset,count) else{stopLearning();return}
  if changed==w.source {watch?.pending=nil;return}
  if w.pending != changed {w.pending=changed;w.since=now;watch=w;return}
  guard now-w.since>=1.5 else{return}
  // Stop at prose edits. Never expand the watch to cover a new sentence.
  guard let c=Correction.find(w.source,changed) else{stopLearning();return}
  learn(c)
  w.source=changed;w.length=length;w.pending=nil;watch=w
 }
 var dictionaryURL:URL{store.appendingPathComponent("Dictionary.txt")}
 func vocabulary()->Vocabulary{
  let file=(try? String(contentsOf:dictionaryURL,encoding:.utf8)) ?? ""
  if let cachedVocab=cachedVocab,file==cachedSource{return cachedVocab}
  let value=Vocabulary(file);cachedSource=file;cachedVocab=value;return value
 }
 @objc func editDictionary(){
  stopLearning()
  let settings=NSWorkspace.OpenConfiguration()
  NSWorkspace.shared.open([dictionaryURL],withApplicationAt:URL(fileURLWithPath:"/System/Applications/TextEdit.app"),configuration:settings){_,error in
   if error != nil {DispatchQueue.main.async{NSWorkspace.shared.activateFileViewerSelecting([self.dictionaryURL])}}
  }
 }
 var smart:Bool{!prefs.bool(forKey:"disableSmart")}
 var mode:Int{prefs.object(forKey:"continuationMode") as? Int ?? 1}
 var rate:Int{max(1,prefs.object(forKey:"typingWPM") as? Int ?? 40)}
 var tail=""
 var duration=0.0
 struct Totals:Codable {
  var timedWords:Int?
  var elapsed:Double?
  func saving(_ rate:Int)->String{
   guard let words=timedWords,let time=elapsed else{return "—"}
   let seconds=max(0,Int((Double(words)*60/Double(max(rate,1))-time).rounded()))
   if seconds<60{return "\(seconds)s"}
   if seconds<3600{return "\(seconds/60)m \(seconds%60)s"}
   return "\(seconds/3600)h \(seconds%3600/60)m"
  }
  var words=0, sessions=0, today=0, day=Date()
  var since=Date()
  mutating func add(_ s:String,on date:Date,seconds:Double?=nil){
   let count=s.split(whereSeparator:{$0.isWhitespace}).filter{$0.contains(where:{$0.isLetter || $0.isNumber})}.count
   if !Calendar.current.isDate(day,inSameDayAs:date){today=0;day=date}
   words+=count;today+=count;sessions+=1
   if let seconds=seconds {timedWords=(timedWords ?? 0)+count;elapsed=(elapsed ?? 0)+seconds}
   since=min(since,date)
  }
 }
 var totals=Totals()
 let prefs=UserDefaults.standard
 var previousField:AXUIElement?
 var previousAt=Date.distantPast
 var statsPanel:NSPanel?
 var pauseDelay:Double{prefs.object(forKey:"pauseDelay") as? Double ?? 3}
 var singleLine:Bool{prefs.bool(forKey:"singleLine")}
 func saveStats(){
  if let data=try? JSONEncoder().encode(totals){prefs.set(data,forKey:"wordStatsV1")}
 }
 func loadStats(){
  if let data=prefs.data(forKey:"wordStatsV1"),let stored=try? JSONDecoder().decode(Totals.self,from:data){totals=stored}
  else {for entry in history.reversed(){totals.add(entry.text,on:entry.when)};saveStats()}
 }
 @objc func stats(){
  if let old=statsPanel,old.isVisible {old.close();return}
  let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:334,height:304),styleMask:[.titled,.closable,.nonactivatingPanel,.fullSizeContentView],backing:.buffered,defer:false)
  panel.title="Hush Type";panel.titleVisibility = .hidden;panel.titlebarAppearsTransparent=true
  panel.isReleasedWhenClosed=false;panel.isFloatingPanel=true;panel.hidesOnDeactivate=false
  panel.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
  let glass=NSGlassEffectView(frame:panel.contentView!.bounds)
  glass.cornerRadius=22;glass.appearance=NSAppearance(named:.darkAqua)
  let v=NSView(frame:glass.bounds);glass.contentView=v;panel.contentView=glass
  func text(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight,_ c:NSColor = .white){
   let l=NSTextField(labelWithString:s);l.font = .monospacedDigitSystemFont(ofSize:size,weight:weight)
   l.textColor=c;l.sizeToFit();l.setFrameOrigin(NSPoint(x:x,y:y));v.addSubview(l)
  }
  let soft=NSColor.white.withAlphaComponent(0.72)
  text("Hush Type",127,276,13,.semibold)
  text(totals.words.formatted(),20,203,39,.semibold)
  let d=totals.since.formatted(date:.abbreviated,time:.omitted)
  text("Words counted since "+d,22,187,12,.regular,soft)
  let rule=NSBox(frame:NSRect(x:22,y:170,width:290,height:1));rule.boxType = .separator;v.addSubview(rule)
  let today=Calendar.current.isDateInToday(totals.day) ? totals.today:0
  text(today.formatted(),21,123,23,.medium);text("Words today",22,105,12,.regular,soft)
  text(totals.sessions.formatted(),179,123,23,.medium);text("Dictations",180,105,12,.regular,soft)
  let bottomRule=NSBox(frame:NSRect(x:22,y:88,width:290,height:1));bottomRule.boxType = .separator;v.addSubview(bottomRule)
  text(totals.saving(rate),21,40,24,.semibold,NSColor.systemMint)
  text("Estimated time saved",151,50,13,.medium)
  text("Typing at \(rate) wpm",151,31,12,.regular,soft)
  text("Based on timed dictations since this update",22,10,11,.regular,soft)
  if let f=NSScreen.main?.visibleFrame {
   let x=item.button?.window?.frame.midX ?? f.midX
   panel.setFrameTopLeftPoint(NSPoint(x:max(f.minX+10,min(f.maxX-344,x-167)),y:f.maxY-10))
  }
  statsPanel=panel;panel.orderFrontRegardless()
 }
 struct Entry:Codable {
  let when:Date
  let text:String
  var original:String?
  var timing:String?
  var aiDraft:String?
  var review:String?
  var suggestion:String?
 }
 let store=URL(fileURLWithPath:NSHomeDirectory()+"/Library/Application Support/local.craigtalbot.QwenDictation",isDirectory:true)
 var history:[Entry]=[]
 var savedOK=true
 func loadHistory(){
  let file=store.appendingPathComponent("history.json")
  if fm.fileExists(atPath:file.path){
   do{history=Array(try JSONDecoder().decode([Entry].self,from:Data(contentsOf:file)).prefix(10))}
   catch{savedOK=false}
  }
  recent=history.first?.text ?? "";loadStats();buildMenu()
 }
 func saveHistory(){
  do{
   try fm.createDirectory(at:store,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
   let file=store.appendingPathComponent("history.json")
   if history.isEmpty {
    if fm.fileExists(atPath:file.path){try fm.removeItem(at:file)}
   }else{
    try JSONEncoder().encode(history).write(to:file,options:.atomic)
    try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
    var path=file;var values=URLResourceValues();values.isExcludedFromBackup=true;try? path.setResourceValues(values)
   }
   savedOK=true
  }catch{savedOK=false}
  buildMenu()
 }
 func remember(_ text:String,original:String?=nil,timing:String?=nil,aiDraft:String?=nil,review:String?=nil){
  recent=text;version+=1;updateActivity(text)
  totals.add(text,on:Date(),seconds:duration);saveStats()
  if statsPanel?.isVisible==true {statsPanel?.close();stats()}
  history.insert(Entry(when:Date(),text:text,original:original,timing:timing,aiDraft:aiDraft,review:review),at:0)
  history=Array(history.prefix(10))
  saveHistory()
 }
 @objc func clearHistory(){
  stopLearning()
  stopReview();recent="";tail="";inserted=nil;history.removeAll();version+=1
  if !copyButton.isHidden {endWave()}
  saveHistory()
 }
 func copyText(_ text:String){
  guard !text.isEmpty else{return}
  let b=NSPasteboard.general;b.prepareForNewContents(with:.currentHostOnly);b.setString(text,forType:.string)
 }
 @objc func copyEntry(_ sender:NSMenuItem){
  guard let value=sender.representedObject as? String else{return}
  copyText(value)
  if recorder==nil && !busy {
   place(44);copyButton.isHidden=false
   copyButton.image=NSImage(systemSymbolName:"checkmark",accessibilityDescription:"Copied")
   copyButton.contentTintColor = .systemMint
   panel.orderFrontRegardless();dismissAfter(0.75)
  }
 }
 func buildMenu(){
  menu.removeAllItems();menu.addItem(label)
  func row(_ name:String,_ icon:String,_ action:Selector,_ key:String="")->NSMenuItem{
   let r=menu.addItem(withTitle:name,action:action,keyEquivalent:key)
   r.target=self;r.image=NSImage(systemSymbolName:icon,accessibilityDescription:nil);return r
  }
  _=row("Open Dashboard…","sidebar.left",#selector(dashboard),",")
  if !recent.isEmpty {row("Copy Last Dictation","doc.on.doc",#selector(copyEntry(_:))).representedObject=recent}
  _=row("History…","clock",#selector(openHistory))
  recoveryMenu()
  if !savedOK {menu.addItem(withTitle:"History storage unavailable",action:nil,keyEquivalent:"")}
  menu.addItem(.separator())
  row("Quit Hush Type","power",#selector(quit),"q").toolTip="Restores Apple Dictation on Fn"
 }
 func startServer(){
  ready=false;try? fm.removeItem(atPath:socket)
  let p=Process();p.executableURL=URL(fileURLWithPath:"/opt/homebrew/bin/llama-server")
  p.arguments=["-m",base+"Qwen3-ASR-0.6B-Q8_0.gguf","--mmproj",base+"mmproj-Qwen3-ASR-0.6B-Q8_0.gguf","--host",socket,"--no-ui","-c","4096","-np","1","--log-disable"]
  p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
  do{try p.run();server=p}catch{status("Qwen failed to launch");return}
  DispatchQueue.global().async {
   for _ in 0..<100 {
    guard p.isRunning else{return}
    if run("/usr/bin/curl",["-q","--noproxy","*","-fs","--max-time","1","--unix-socket",socket,"http://localhost/health"]) != nil {
     DispatchQueue.main.async{self.ready=true;self.check()};return
    }
    Thread.sleep(forTimeInterval:0.25)
   }
   DispatchQueue.main.async{self.status("Qwen unavailable · relaunch")}
  }
 }
 func check(){
  if server?.isRunning != true {
   ready=false
   if !busy && recorder==nil && Date()>restartAfter {restartAfter=Date().addingTimeInterval(30);status("Restarting Qwen…");startServer()}
   return
  }
  guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else {status("Allow Microphone","mic.slash");disable();return}
  if !AXIsProcessTrusted(){
   status("Allow Accessibility","lock");disable()
   if !asked {asked=true;_ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)}
   return
  }
  if ready && monitor==nil {
   monitor=NSEvent.addGlobalMonitorForEvents(matching:[.flagsChanged,.keyDown]){[weak self] e in self?.key(e)}
   if monitor != nil {warmRecorder();changeFn(true);status("Ready · Qwen 0.6B")}
  }
 }
 func disable(){stopLearning();if let m=monitor {NSEvent.removeMonitor(m);monitor=nil;cancel()};changeFn(false)}
 func key(_ e:NSEvent){
  if e.type == .keyDown {
   if !(e.keyCode==9 && e.modifierFlags.contains(.command)){previousField=nil;tail=""}
   if e.keyCode==53 || (down && recorder != nil){cancel();chord=true};return
  }
  guard e.keyCode==63 else{return}
  let pressed=e.modifierFlags.contains(.function)
  if pressed==down{return};down=pressed
  if pressed {
   if !ready && recorder==nil {show("Qwen is starting…");return}
   chord=false
   if !e.modifierFlags.intersection([.command,.shift,.option,.control]).isEmpty || busy {return}
   if recorder != nil {finish();return}
   startTime=ProcessInfo.processInfo.systemUptime;begin()
  }else if !chord && recorder != nil && ProcessInfo.processInfo.systemUptime-startTime>0.55 {finish()}
 }
 func begin(){
  stopLearning()
  if finishCue?.isPlaying==true {finishCue?.stop()}
  guard let pid=NSWorkspace.shared.frontmostApplication?.processIdentifier else{return}
  target=pid;stopReview();live=LivePass();live.automatic=autoPolish
  do{
   let rec=try primed ?? newRecorder();primed=nil
   guard rec.record(forDuration:120) else{show("Microphone unavailable");return}
   recorder=rec;playCue();status("Listening","mic.fill");listen()
   let chosen=style
   resolvedStyle=chosen == .auto ? Style.current(pid):chosen
  }catch{show("Check microphone input")}
 }
 func audioRecorderDidFinishRecording(_ r:AVAudioRecorder,successfully ok:Bool){if recorder===r {if ok {finish()}else{cancel()}}}
 @objc func cancel(){if let r=recorder {recorder=nil;r.stop();try? fm.removeItem(at:wav);status("Ready · Qwen 0.6B");endWave();_=live.cancel();live=LivePass();warmRecorder()}}
 func finish(){
  guard let r=recorder else{return}
  audioTime=max(r.currentTime,ProcessInfo.processInfo.systemUptime-startTime)
  recorder=nil;r.stop();processing();playFinish()
  let job=live;job.stopPreview();live=LivePass()
  let stored=stash();activeFile=stored
  guard let bytes=try? Data(contentsOf:stored ?? wav),bytes.count>6400 else{
   if let f=stored,let n=try? fm.attributesOfItem(atPath:f.path)[.size] as? Int,n<=6400{try? fm.removeItem(at:f)}
   activeFile=nil;endWave();status("Ready · Qwen 0.6B");buildMenu();warmRecorder();return
  }
  let delay=pauseDelay,separator=singleLine ? "\n":"\n\n"
  busy=true;status("Transcribing…","ellipsis.circle")
  let vocab=vocabulary(),smartNow=smart,ending=mode,active=resolvedStyle,fast=cleanup,voice=commands,automatic=autoPolish && job.automatic
  DispatchQueue.global(qos:.userInitiated).async {
   let original=job.final(bytes,delay,separator)
   let raw=original.map(removeFillers)
   let ready=job.edits.finish()
   let draft=raw.map{value in
    automatic ? LocalEdits.apply(value,ready:ready,separator:separator):value
   }
   let modelDraft=automatic && !ready.isEmpty && draft != raw.map(LocalEdits.restart) ? draft:nil
   let timing=job.timing
   let output=draft.map{EditSpeech.process($0,vocab:vocab,smart:smartNow,mode:ending,style:active,cleanup:fast,commands:voice)}
   DispatchQueue.main.async{
    self.activeFile=nil;self.busy=false;self.endWave();self.status("Ready · Qwen 0.6B")
    defer{self.warmRecorder()}
    guard let raw=raw,let result=output else{self.buildMenu();self.show("Retry from the Hush Type menu");return}
    if raw.isEmpty || result.0.isEmpty {
     if !job.spoken {try? fm.removeItem(at:stored ?? wav)}else{self.buildMenu()}
     return
    }
    if self.commandOnly(raw) {try? fm.removeItem(at:stored ?? wav);return}
    var (s,isOpen)=result
    if s=="\n" || s=="\n\n"{
     self.tail="";try? fm.removeItem(at:stored ?? wav);self.sendWhenReleased(s,20);return
    }
    if self.mode != 0 && !self.tail.isEmpty && self.target==NSWorkspace.shared.frontmostApplication?.processIdentifier && Date().timeIntervalSince(self.previousAt)<180,let old=self.previousField,let f=focused(self.target),f==old,attribute(f,kAXSubroleAttribute) as? String != "AXSecureTextField",matchesTail(f,self.tail) {
     s=continued(s,vocab)
    }
    self.duration=ProcessInfo.processInfo.systemUptime-self.startTime
    self.tail=isOpen ? String(s.suffix(28)):""
    self.remember(s,original:original,timing:timing,aiDraft:modelDraft,review:automatic ? nil:"Auto polish off")
    defer{if automatic && modelDraft==nil {self.suggestEdit()}}
    if self.savedOK {try? fm.removeItem(at:stored ?? wav);self.buildMenu()}
    guard self.target==NSWorkspace.shared.frontmostApplication?.processIdentifier, AXIsProcessTrusted() else{self.recover();return}
    self.sendWhenReleased(s,20)
   }
  }
 }
 func sendWhenReleased(_ s:String,_ tries:Int){
  if target != NSWorkspace.shared.frontmostApplication?.processIdentifier || tries==0 || busy || recorder != nil {recover();return}
  if down {DispatchQueue.main.asyncAfter(deadline:.now()+0.05){self.sendWhenReleased(s,tries-1)};return}
  paste(s)
 }
 func paste(_ raw:String){
  let token=version
  let field=focused(target)
  if let f=field {
   if attribute(f,kAXSubroleAttribute) as? String == "AXSecureTextField" {recover();return}
   if let role=attribute(f,kAXRoleAttribute) as? String,["AXButton","AXCheckBox","AXRadioButton","AXMenuItem","AXSlider"].contains(role){recover();return}
  }
  let before=field.flatMap(selection)
  let same=field != nil && field==previousField && Date().timeIntervalSince(previousAt)<180
  let s=raw.hasPrefix("\n") ? raw:insertion(raw,field,before,same)
  guard target==NSWorkspace.shared.frontmostApplication?.processIdentifier else{recover();return}
  let b=NSPasteboard.general
  let saved=(b.pasteboardItems ?? []).map{item -> NSPasteboardItem in
   let c=NSPasteboardItem();for t in item.types {if let d=item.data(forType:t){c.setData(d,forType:t)}};return c}
  guard target==NSWorkspace.shared.frontmostApplication?.processIdentifier else{recover();return}
  b.prepareForNewContents(with:.currentHostOnly);guard b.setString(s,forType:.string) else{b.writeObjects(saved);recover();return};let n=b.changeCount
  inserted=nil;previousField=field;previousAt=Date()
  for k in [true,false]{let e=CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:k);e?.flags=[.maskCommand];e?.post(tap:.cghidEventTap)}
  DispatchQueue.main.asyncAfter(deadline:.now()+0.16){
   guard token==self.version,self.recorder==nil,!self.busy else{return}
   self.startLearning(field,before,s)
  }
  DispatchQueue.main.asyncAfter(deadline:.now()+0.48){
   guard token==self.version,self.recorder==nil,!self.busy else{return}
   if !landed(field,before,s){if !s.hasPrefix("\n"){self.recover()}} else {
    if let f=field,let from=before?.location {self.inserted=InsertionRecord(pid:self.target,field:f,start:from,text:s)}
    if self.watch==nil {self.startLearning(field,before,s)}
    self.success()
   }
  }
  DispatchQueue.main.asyncAfter(deadline:.now()+0.65){if b.changeCount==n {b.prepareForNewContents(with:.currentHostOnly);if !saved.isEmpty {b.writeObjects(saved)}}}
 }
 func applicationWillTerminate(_ n:Notification){disable();if server?.isRunning==true {server?.terminate()};try? fm.removeItem(at:wav)}
}
let app=NSApplication.shared
let helper=Helper();app.delegate=helper;app.setActivationPolicy(.accessory);app.run()
