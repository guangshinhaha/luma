import SwiftUI

@MainActor struct OpenAISettings: View {
    let store: Store
    let initial: CloudDraft?
    @State private var key = ""
    @AppStorage("openaiKeySaved") private var saved = false
    @AppStorage("openaiModel") private var model = OpenAIService.defaultModel
    @State private var issue = ""
    @State private var question = ""
    @State private var useExcerpts = false
    @State private var updating = false
    @State private var remove = false
    var proposal: CloudDraft {
        CloudDraft(question:question,sourceText:initial?.sourceText ?? "",fromComposer:initial?.fromComposer ?? false)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            Label("Optional · Billed to your OpenAI API account",systemImage:"cloud").font(TypeScale.label).foregroundStyle(Ink.blue)
            if !saved || updating {
                SecureField("OpenAI API key",text:$key).textFieldStyle(.roundedBorder)
                HStack {
                    Text("Stored in your Mac’s Keychain.").captionStyle()
                    Spacer()
                    if saved { Button("Cancel update") { key = ""; updating = false } }
                    Button("Save key") {
                        do {
                            guard key.clean.hasPrefix("sk-"), key.clean.count >= 20, !key.clean.contains(where:{ $0.isWhitespace }) else {
                                throw Problem("Check that you pasted a complete API key.")
                            }
                            try KeyVault.put(Data(key.clean.utf8),for:OpenAIService.account)
                            saved = true
                            updating = false
                            key = ""
                            issue = ""
                        } catch { issue = error.localizedDescription }
                    }.disabled(key.isEmpty)
                }
            } else {
                HStack {
                    Label("Key saved in Keychain",systemImage:"key").captionStyle()
                    Spacer()
                    Button("Replace") { updating = true }
                    Button("Remove…") { remove = true }
                        .alert("Remove the OpenAI key from Keychain?",isPresented:$remove) {
                            Button("Cancel",role:.cancel) {}
                            Button("Remove",role:.destructive) {
                                do { try KeyVault.delete(OpenAIService.account); saved = false; key = "" }
                                catch { issue = error.localizedDescription }
                            }
                        }
                }
            }
            Picker("Model",selection:$model) {
                Text("GPT-5.4 mini").tag("gpt-5.4-mini")
                Text("GPT-5.4").tag("gpt-5.4")
                Text("GPT-6.3 Astra").tag("gpt-6.3-astra")
            }
            Divider()
            if let initial {
                Text("Review what will go to OpenAI").font(TypeScale.label)
                TextEditor(text:$question).font(TypeScale.body).scrollContentBackground(.hidden).padding(8).frame(height:82).card(radius:10)
                if !initial.sourceText.isEmpty {
                    Toggle("Include the following public web excerpts",isOn:$useExcerpts)
                    ScrollView {
                        Text(verbatim:proposal.text(includeSources:true).dropFirst(question.clean.count).description.clean)
                            .font(TypeScale.small).foregroundStyle(Ink.muted).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(height:76)
                }
                Text("Only the reviewed text goes to the Responses API. No files, inbox access, prior chats or tools are included. Luma requests store=false. OpenAI’s data retention terms still apply.").captionStyle().fixedSize(horizontal:false,vertical:true)
            } else {
                Text("Chat and browser summaries use the local model by default. Choose Actions → Ask OpenAI or type /openai followed by your question. Each request has a separate review before sending.").fixedSize(horizontal:false,vertical:true)
                Text("Saving a key makes no API call. Pricing and model availability depend on your OpenAI project.").captionStyle().fixedSize(horizontal:false,vertical:true)
                if store.online {
                    HStack(spacing:17) {
                        Link("Manage API keys ↗",destination:URL(string:"https://platform.openai.com/api-keys")!)
                        Link("Data controls ↗",destination:URL(string:"https://developers.openai.com/api/docs/guides/your-data")!)
                    }
                }
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Spacer()
                if initial != nil {
                    Button("Cancel") { store.panel = nil }.buttonStyle(.plain).padding(.trailing,8)
                    Button("Send to OpenAI") {
                        do {
                            guard let data = try KeyVault.get(OpenAIService.account), let value = String(data:data,encoding:.utf8) else {
                                saved = false
                                throw Problem("Save your OpenAI key first.")
                            }
                            try store.askOpenAI(proposal,model:model,includeSources:useExcerpts,key:value)
                        } catch { issue = error.localizedDescription }
                    }.buttonStyle(Primary()).disabled(!saved || updating || !store.online || question.clean.isEmpty || store.generating != nil)
                } else { Button("Done") { store.panel = nil }.buttonStyle(Primary()) }
            }
        }.onAppear { question = initial?.question ?? "" }.onDisappear { key = "" }
    }
}
