# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "yaml"

RSpec.describe "post-merge seed refresh dispatch" do
  %w[cratesio rubygems].each do |registry|
    context "for #{registry}" do
      let(:registry) { registry }

      it "waits for a completed run's refresh job to report its conclusion" do
        run_dispatch([completed_run(job("in_progress")), completed_run(job("completed", "success"))]) do |result|
          expect(result.fetch(:status)).to be_success, result.fetch(:output)
          expect(result.fetch(:views)).to eq(2)
          expect(result.fetch(:summary)).to include("refresh completed for exact main SHA")
        end
      end

      it "fails when the refresh job fails" do
        run_dispatch([completed_run(job("completed", "failure"), "failure")]) do |result|
          expect(result.fetch(:status)).not_to be_success
          expect(result.fetch(:output)).to include("refresh run 101 concluded failure")
        end
      end

      it "dispatches again after a skipped refresh" do
        views = [completed_run(job("completed", "skipped")), completed_run(job("completed", "success"))]
        run_dispatch(views) do |result|
          expect(result.fetch(:status)).to be_success, result.fetch(:output)
          expect(result.fetch(:dispatches)).to eq(2)
          expect(result.fetch(:summary)).to include("Protected refresh run: 102")
        end
      end

      %w[success failure].each do |run_conclusion|
        it "fails when a completed #{run_conclusion} run's refresh job never settles" do
          run_dispatch([completed_run(job("in_progress"), run_conclusion)]) do |result|
            expect(result.fetch(:status)).not_to be_success
            expect(result.fetch(:views)).to eq(12)
            expect(result.fetch(:output)).to include("could not resolve the refresh result of completed run 101")
          end
        end
      end

      it "defers to the protected run while it is still in progress" do
        run_dispatch([{ "status" => "in_progress", "conclusion" => "", "jobs" => [job("in_progress")] }]) do |result|
          expect(result.fetch(:status)).to be_success, result.fetch(:output)
          expect(result.fetch(:views)).to eq(1)
          expect(result.fetch(:summary)).to include("The protected run is still in_progress")
        end
      end

      it "leaves a failure the refresh already reported to the refresh" do
        run = completed_run(job("completed", "failure"), "failure", issue_job: issue_job("completed", "success"))
        run_dispatch([run]) do |result|
          expect(result.fetch(:status)).not_to be_success
          expect(result.fetch(:refresh_reported)).to eq("true")
        end
      end

      it "waits for the refresh's issue job before deciding whether it reported" do
        refresh_job = job("completed", "failure")
        views = [issue_job("in_progress"), issue_job("completed", "success")].map do |reporting|
          completed_run(refresh_job, "failure", issue_job: reporting)
        end
        run_dispatch(views) do |result|
          expect(result.fetch(:views)).to eq(2)
          expect(result.fetch(:refresh_reported)).to eq("true")
        end
      end

      it "reports a failed refresh whose own issue job failed" do
        run = completed_run(job("completed", "failure"), "failure", issue_job: issue_job("completed", "failure"))
        run_dispatch([run]) do |result|
          expect(result.fetch(:status)).not_to be_success
          expect(result.fetch(:refresh_reported)).to eq("false")
        end
      end

      it "reports a dispatched run it cannot identify" do
        run_dispatch([], listed_attempts: []) do |result|
          expect(result.fetch(:status)).not_to be_success
          expect(result.fetch(:output)).to include("could not identify the dispatched refresh run")
          expect(result.fetch(:refresh_reported)).to eq("false")
        end
      end

      it "does not carry a reported attempt over to a later unidentified one" do
        run = completed_run(job("completed", "cancelled"), "cancelled", issue_job: issue_job("completed", "success"))
        run_dispatch([run], listed_attempts: [1]) do |result|
          expect(result.fetch(:status)).not_to be_success
          expect(result.fetch(:dispatches)).to eq(2)
          expect(result.fetch(:refresh_reported)).to eq("false")
        end
      end

      it "runs the listener issue job only for failures the refresh did not report" do
        reporter = workflow.fetch("jobs").fetch("listener-issue")

        expect(reporter.fetch("needs")).to eq("dispatch")
        expect(reporter.fetch("permissions")).to eq("issues" => "write")
        expect(reporter.fetch("if")).to eq(
          "${{ always() && (needs.dispatch.result == 'failure' || needs.dispatch.result == 'cancelled') && " \
          "needs.dispatch.outputs.refresh_reported != 'true' }}"
        )
        expect(workflow.dig("jobs", "dispatch", "outputs")).to eq(
          "refresh_reported" => "${{ steps.dispatch.outputs.refresh_reported }}"
        )
      end

      it "opens an issue under the title a successful refresh closes" do
        refresh = YAML.safe_load_file(Hanami.app.root.join(".github", "workflows", "refresh-data.yml"))
        shared_title = refresh.dig("jobs", "refresh-issue", "steps", 0, "env", "ISSUE_TITLE")
                              .sub("${{ inputs.registry || 'rubygems' }}", registry)

        run_listener_issue(open_issues: "") do |result|
          expect(result.fetch(:status)).to be_success, result.fetch(:output)
          expect(result.fetch(:calls)).to include("issue create --title #{shared_title} --body")
          expect(result.fetch(:calls)).to include("https://example.test/listener", "https://example.test/pull/12")
          expect(result.fetch(:calls)).not_to include("issue comment")
        end
      end

      it "comments on the open refresh issue instead of opening another" do
        run_listener_issue(open_issues: "304\n305\n") do |result|
          expect(result.fetch(:status)).to be_success, result.fetch(:output)
          expect(result.fetch(:calls)).to include("issue comment 304 --body")
          expect(result.fetch(:calls)).not_to include("issue create", "issue comment 305")
        end
      end

      it "fails visibly when GitHub never accepts the issue" do
        run_listener_issue(open_issues: "", reject: "issue create") do |result|
          expect(result.fetch(:status)).not_to be_success
          expect(result.fetch(:calls).scan("issue create").length).to eq(3)
        end
      end
    end
  end

  def workflow
    YAML.safe_load_file(Hanami.app.root.join(".github", "workflows", "refresh-#{registry}-after-seed-merge.yml"))
  end

  def job(status, conclusion = "")
    { "name" => "Refresh registry data", "status" => status, "conclusion" => conclusion }
  end

  def issue_job(status, conclusion = "")
    { "name" => "Open/close refresh issue", "status" => status, "conclusion" => conclusion }
  end

  def completed_run(refresh_job, conclusion = "success", issue_job: nil)
    { "status" => "completed", "conclusion" => conclusion, "jobs" => [refresh_job, issue_job].compact }
  end

  def run_listener_issue(open_issues:, reject: "none")
    step = workflow.fetch("jobs").fetch("listener-issue").fetch("steps").first
    Dir.mktmpdir("rakkan-listener-issue") do |directory|
      calls = File.join(directory, "calls")
      write_executable(directory, "gh", <<~'BASH')
        #!/usr/bin/env bash
        printf '%s\n' "$*" >> "${CALLS}"
        [[ "$*" == "${REJECT}"* ]] && exit 1
        case "$*" in
          "api --paginate --method GET "*) printf '%s' "${OPEN_ISSUES}" ;;
          "issue "*) ;;
          *) echo "unexpected gh $*" >&2; exit 1 ;;
        esac
      BASH
      write_executable(directory, "sleep", "#!/usr/bin/env bash\n")
      env = {
        "CALLS" => calls,
        "GH_REPO" => "starhaven-io/rakkan",
        "ISSUE_TITLE" => step.dig("env", "ISSUE_TITLE"),
        "LISTENER_RESULT" => "failure",
        "OPEN_ISSUES" => open_issues,
        "PATH" => "#{directory}:#{ENV.fetch("PATH")}",
        "PR_URL" => "https://example.test/pull/12",
        "REJECT" => reject,
        "RUN_URL" => "https://example.test/listener"
      }
      output, status = Open3.capture2e(env, "bash", "-euo", "pipefail", "-c", step.fetch("run"))
      yield(status:, output:, calls: File.read(calls))
    end
  end

  def run_dispatch(views, listed_attempts: [1, 2, 3])
    step = workflow.fetch("jobs").fetch("dispatch").fetch("steps").first
    Dir.mktmpdir("rakkan-dispatch") do |directory|
      calls = File.join(directory, "calls")
      summary = File.join(directory, "summary")
      File.write(calls, "")
      File.write(File.join(directory, "views.json"), JSON.generate(views))
      write_stubs(directory)
      outputs = File.join(directory, "outputs")
      File.write(outputs, "")
      runs = listed_attempts.map do |attempt|
        { databaseId: 100 + attempt, displayTitle: "Refresh Data (#{registry}) [7-1-#{attempt}]" }
      end
      env = {
        "CALLS" => calls,
        "GITHUB_OUTPUT" => outputs,
        "GITHUB_RUN_ATTEMPT" => "1",
        "GITHUB_RUN_ID" => "7",
        "GITHUB_STEP_SUMMARY" => summary,
        "MERGE_SHA" => "a" * 40,
        "PATH" => "#{directory}:#{ENV.fetch("PATH")}",
        "PR_NUMBER" => "12",
        "PR_URL" => "https://github.com/starhaven-io/rakkan/pull/12",
        "REGISTRY" => registry,
        "REPOSITORY" => "starhaven-io/rakkan",
        "RUNS_JSON" => JSON.generate(runs),
        "VIEWS" => File.join(directory, "views.json")
      }
      output, status = Open3.capture2e(env, "bash", "-euo", "pipefail", "-c", step.fetch("run"))
      logged = File.readlines(calls, chomp: true)
      yield(
        status:, output:,
        views: logged.count { |call| call.start_with?("run view ") },
        dispatches: logged.count { |call| call.start_with?("workflow run ") },
        refresh_reported: File.read(outputs).scan(/^refresh_reported=(\w+)$/).flatten.last,
        summary: File.exist?(summary) ? File.read(summary) : ""
      )
    end
  end

  def write_stubs(directory)
    write_executable(directory, "gh", <<~'BASH')
      #!/usr/bin/env bash
      printf '%s\n' "$*" >> "${CALLS}"
      case "$*" in
        "api --paginate --slurp "*) printf '[[{"filename":"seed/%s/manifest.json","status":"modified"}]]\n' "${REGISTRY}" ;;
        "api "*"/git/ref/heads/main "*) printf '%s\n' "${MERGE_SHA}" ;;
        "api "*"/compare/"*) printf 'identical\n' ;;
        "workflow run "* | "run watch "*) ;;
        "run list "*) printf '%s\n' "${RUNS_JSON}" ;;
        "run view "*)
          index=$(( $(grep -c '^run view ' "${CALLS}") - 1 ))
          jq -c --argjson index "${index}" '.[[$index, length - 1] | min]' "${VIEWS}"
          ;;
        *) echo "unexpected gh $*" >&2; exit 1 ;;
      esac
    BASH
    write_executable(directory, "timeout", <<~BASH)
      #!/usr/bin/env bash
      shift
      exec "$@"
    BASH
    write_executable(directory, "sleep", "#!/usr/bin/env bash\n")
  end

  def write_executable(directory, name, source)
    path = File.join(directory, name)
    File.write(path, source)
    FileUtils.chmod(0o755, path)
  end
end
