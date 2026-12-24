import Foundation
import Testing
@testable import DictationCore

private struct EchoModel: TextModel {
    func reply(to message: String, instructions: String, timeout: TimeInterval) async throws -> String {
        "```markdown\n\(instructions)|\(message)\n```"
    }
}

struct WorkflowTests {
    @Test func theTextGoesWhereThePlaceholderIs() {
        let request = Workflow.request(prompt: "Rewrite: {{text}} now", text: "hi")
        #expect(request.message == "Rewrite: hi now")
        #expect(!request.instructions.contains("{{text}}"))
    }

    @Test func withoutAPlaceholderTheTextFollowsThePrompt() {
        let request = Workflow.request(prompt: "Translate to German.", text: "hi")
        #expect(request == ("Translate to German.", "hi"))
    }

    @Test func theBoosterHasAPlaceForTheText() {
        #expect(Workflow.promptBooster.prompt.contains(Workflow.placeholder))
    }

    @Test func builtInPromptsMatchTheirFiles() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../docs/prompts/workflows").standardized
        for (file, workflow) in [("email", Workflow.email), ("todo", .todo), ("german", .german), ("shorter", .shorter)] {
            let text = try String(contentsOf: folder.appending(path: "\(file).txt"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(workflow.prompt == text)
            #expect(workflow.prompt.contains(Workflow.placeholder))
        }
        #expect(Set(Workflow.builtIn.map(\.id)).count == Workflow.builtIn.count)
    }

    @Test func nothingSavedMeansTheBuiltInsAndAnEmptyListStaysEmpty() {
        #expect(Workflow.decode(Data()) == Workflow.builtIn)
        #expect(Workflow.decode(Workflow.encode([])) == [])
    }

    @Test func anOuterCodeFenceIsRemovedButInnerOnesStay() {
        #expect(Workflow.unfenced("```markdown\n# Title\n```") == "# Title")
        #expect(Workflow.unfenced("Run:\n```\nls\n```") == "Run:\n```\nls\n```")
        #expect(Workflow.unfenced("```\na\n```\nand\n```\nb\n```") == "```\na\n```\nand\n```\nb\n```")
    }

    @Test func theProcessorSendsTheRequestAndUnfencesTheReply() async throws {
        let reply = try await WorkflowProcessor(model: EchoModel())
            .clean(rawTranscript: "hi", systemPrompt: "Shout.", timeout: 1)
        #expect(reply == "Shout.|hi")
    }
}
