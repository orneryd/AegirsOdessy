import SwiftUI

@main struct AegirsOdessyApp:App {
    var body:some Scene {
        WindowGroup {
            Harbor().preferredColorScheme(.dark).tint(.mint)
        }
    }
}

private struct Brand:View {
    let size:CGFloat
    var body:some View {
        VStack(spacing:6) {
            Image("Emblem").resizable().scaledToFit().frame(width:size,height:size)
                .mask(RadialGradient(colors:[.black,.black,.clear],center:.center,startRadius:0,endRadius:size*0.53))
                .accessibilityHidden(true)
            Text("Ægir’s Odessy").font(.system(size:36,weight:.heavy,design:.rounded))
                .lineLimit(1).minimumScaleFactor(0.65)
            Text("by Ornery Development").font(.subheadline).foregroundStyle(.mint)
        }
    }
}

private struct Harbor:View {
    @State private var saves=[Voyage]()
    @State private var active:OceanScene?
    @State private var loading:String?="Loading voyages"
    @State private var editing:Voyage?
    @State private var deleting:Voyage?
    @State private var errorMessage=""
    @State private var help=false

    var body:some View {
        ZStack {
            Color("Abyss").ignoresSafeArea()
            if let active {
                OceanView(sea:active,exit:{leave(active)}).disabled(loading != nil)
            } else if loading==nil {
                library
            }
            if let loading {
                Color("Abyss").ignoresSafeArea()
                VStack(spacing:24) {
                    Brand(size:190)
                    ProgressView(loading).tint(.mint)
                }
            }
        }
        .task {
            guard loading != nil,active==nil else{return}
            refresh()
            try? await Task.sleep(for:.milliseconds(750))
            loading=nil
        }
        .sheet(item:$editing) { item in
            let renaming=saves.contains{$0.id==item.id}
            Editor(initial:item,renaming:renaming) { updated in
                editing=nil
                if renaming {
                    do {try updated.write();refresh()} catch {errorMessage=error.localizedDescription}
                } else { start(updated,create:true) }
            }.presentationDetents([.medium,.large])
        }
        .alert("Delete voyage?",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting=nil}}),presenting:deleting) { item in
            Button("Delete",role:.destructive) {
                do {try item.remove();refresh()} catch {errorMessage=error.localizedDescription}
            }
            Button("Cancel",role:.cancel){}
        } message:{ item in Text("All discoveries and logs in “\(item.name)” will be permanently deleted. Other voyages will be kept.") }
        .alert("Voyage error",isPresented:Binding(get:{!errorMessage.isEmpty},set:{if !$0 {errorMessage=""}})) {
            Button("OK",role:.cancel){}
        } message:{Text(errorMessage)}
        .alert("Pilot guide",isPresented:$help) {Button("Ready",role:.cancel){}} message:{
            Text("Drag to steer. Point down and hold Go to dive. Release to hover. Approach slowly and tap a creature within 15 m. Hold it in view for two seconds. Follow the amber marker to recover black boxes. Your voyage saves automatically.")
        }
    }

    private var library:some View {
        GeometryReader { proxy in
            let wide=proxy.size.width>proxy.size.height
            let layout=wide ? AnyLayout(HStackLayout(spacing:20)):AnyLayout(VStackLayout(spacing:12))
            layout {
                VStack(spacing:20) {
                    Brand(size:wide ? 128:min(230,proxy.size.height*0.27))
                    Button {newVoyage()} label:{
                        Label("New voyage",systemImage:"plus").font(.headline).frame(maxWidth:.infinity,minHeight:38)
                    }.buttonStyle(.borderedProminent).tint(Color(red:1,green:0.73,blue:0.19)).foregroundStyle(.black)
                }.frame(maxWidth:wide ? 275:520)
                VStack(spacing:0) {
                    HStack {
                        Text("SAVED VOYAGES").font(.caption.bold().monospaced()).tracking(2).foregroundStyle(.mint)
                        Spacer()
                        Button("Pilot guide",systemImage:"questionmark.circle"){help=true}.font(.subheadline).frame(minHeight:44)
                    }
                    if saves.isEmpty {
                        Spacer()
                        Text("Your first dive starts at the surface.").foregroundStyle(.secondary)
                        Text("Choose a seed or roll the dice.").foregroundStyle(.secondary)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing:10) {
                                ForEach(saves) { item in row(item) }
                            }
                        }
                    }
                }.frame(maxWidth:520,maxHeight:.infinity)
            }.padding(.horizontal,22).padding(.vertical,8).frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }

    private func row(_ item:Voyage)->some View {
        HStack(spacing:0) {
            Button {start(item,create:false)} label:{
                HStack(spacing:14) {
                    Image(systemName:"play.fill").foregroundStyle(.mint)
                    VStack(alignment:.leading,spacing:5) {
                        Text(item.name).font(.headline).lineLimit(1)
                        Text("Seed \(String(item.seed))").font(.caption.monospacedDigit()).foregroundStyle(.mint)
                        Text(item.played.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(.vertical,14).padding(.leading,16).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Resume "+item.name)
            Menu {
                Button("Rename",systemImage:"pencil"){editing=item}
                Button("New from seed",systemImage:"dice"){newVoyage(item.seed)}
                Button("Copy seed",systemImage:"doc.on.doc"){UIPasteboard.general.string=String(item.seed)}
                Button("Delete voyage",systemImage:"trash",role:.destructive){deleting=item}
            } label:{Image(systemName:"ellipsis.circle").font(.title3).frame(width:52,height:60)}
            .accessibilityLabel("Manage "+item.name)
        }.background(.teal.opacity(0.15),in:RoundedRectangle(cornerRadius:18))
    }

    private func newVoyage(_ seed:UInt64?=nil){
        var n=saves.count+1
        while saves.contains(where:{$0.name=="Voyage \(n)"}) {n+=1}
        editing=Voyage(id:UUID(),name:"Voyage \(n)",seed:seed ?? .random(in:1...999999999),played:.now)
    }

    private func refresh(){
        do {saves=try Voyage.list()} catch {errorMessage=error.localizedDescription}
    }

    private func start(_ item:Voyage,create:Bool){
        guard loading==nil else{return}
        loading=create ? "Generating ocean":"Resuming voyage"
        Task {
            let store=OceanStore(item)
            do {
                let scene=OceanScene(store:store)
                try await scene.begin(create:create)
                var updated=item
                updated.played = .now
                try updated.write()
                active=scene
            } catch {
                _ = try? await store.send("close")
                errorMessage=error.localizedDescription
            }
            loading=nil
        }
    }

    private func leave(_ scene:OceanScene){
        guard loading==nil else{return}
        loading="Saving voyage"
        Task {
            do {
                try await scene.leave()
                active=nil
                try await scene.close()
                refresh()
            } catch {errorMessage=error.localizedDescription}
            loading=nil
        }
    }
}

private struct Editor:View {
    @Environment(\.dismiss) private var dismiss
    let initial:Voyage
    let renaming:Bool
    let save:(Voyage)->Void
    @State private var name:String
    @State private var seed:String

    init(initial:Voyage,renaming:Bool,save:@escaping (Voyage)->Void){
        self.initial=initial;self.renaming=renaming;self.save=save
        _name=State(initialValue:initial.name)
        _seed=State(initialValue:String(initial.seed))
    }
    var body:some View {
        NavigationStack {
            Form {
                Section("Voyage name") { TextField("Name",text:$name).accessibilityLabel("Name") }
                if !renaming {
                    Section {
                        HStack {
                            TextField("World seed",text:$seed).keyboardType(.numberPad).accessibilityLabel("World seed")
                            Button("Shuffle",systemImage:"dice"){seed=String(UInt64.random(in:1...999999999))}
                                .buttonStyle(.borderless)
                        }
                    } header:{Text("World seed")} footer:{
                        Text(UInt64(seed)==nil ? "Enter a whole number from 0 to 18446744073709551615." : "The same seed creates the same ocean. Discoveries and logs stay separate.")
                    }
                }
                Button(renaming ? "Save name":"Start dive") {
                    guard let number=UInt64(seed) else{return}
                    save(Voyage(id:initial.id,name:name.trimmingCharacters(in:.whitespacesAndNewlines),seed:number,played:initial.played))
                }.disabled(UInt64(seed)==nil || name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }.navigationTitle(renaming ? "Rename voyage":"New voyage").navigationBarTitleDisplayMode(.inline)
                .toolbar {ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}}}
        }
    }
}
