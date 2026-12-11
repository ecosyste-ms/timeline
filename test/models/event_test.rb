require "test_helper"

class EventTest < ActiveSupport::TestCase
  test "visible excludes events by hidden actors and repository owners" do
    HiddenUser.create!(login: "HiddenUser")
    actor_event = Event.create!(id: 1, actor: "HIDDENUSER", owner: "other", payload: {}, created_at: Time.current)
    owner_event = Event.create!(id: 2, actor: "other", owner: "HiddenUser", payload: {}, created_at: Time.current)
    visible_event = Event.create!(id: 3, actor: "other", owner: "other", payload: {}, created_at: Time.current)

    assert_equal [visible_event], Event.visible.order(:id).to_a
    assert Event.exists?(actor_event.id)
    assert Event.exists?(owner_event.id)
  end

  test "hidden_event detects hidden actors and repository owners" do
    hidden_logins = Set.new(["hiddenuser"])

    assert Event.hidden_event?({ actor: "HiddenUser", owner: "other" }, hidden_logins)
    assert Event.hidden_event?({ actor: "other", owner: "HIDDENUSER" }, hidden_logins)
    assert_not Event.hidden_event?({ actor: "other", owner: "other" }, hidden_logins)
  end

  test "import_batch skips events by hidden users" do
    HiddenUser.create!(login: "hiddenuser")
    hidden_event = {
      id: "101",
      actor: { login: "HiddenUser" },
      type: "CreateEvent",
      repo: { name: "other/repo" },
      payload: {},
      created_at: Time.current.iso8601
    }
    visible_event = hidden_event.deep_dup.merge(
      id: "102",
      actor: { login: "other" }
    )
    compressed = StringIO.new
    writer = Zlib::GzipWriter.new(compressed)
    writer.write("#{hidden_event.to_json}\n#{visible_event.to_json}\n")
    writer.finish
    compressed.rewind

    capture_io { Event.import_batch(compressed, "hidden-user-test.json.gz") }

    assert_not Event.exists?(101)
    assert Event.exists?(102)
  end

  test "DiscussionEvent action_text for created" do
    event = Event.new(event_type: 'DiscussionEvent', payload: {'action' => 'created'})
    assert_equal 'created a discussion on', event.action_text
  end

  test "DiscussionEvent action_text for edited" do
    event = Event.new(event_type: 'DiscussionEvent', payload: {'action' => 'edited'})
    assert_equal 'edited a discussion on', event.action_text
  end

  test "DiscussionEvent action_text for answered" do
    event = Event.new(event_type: 'DiscussionEvent', payload: {'action' => 'answered'})
    assert_equal 'answered a discussion on', event.action_text
  end

  test "DiscussionEvent html_url" do
    event = Event.new(event_type: 'DiscussionEvent', payload: {
      'discussion' => {'html_url' => 'https://github.com/owner/repo/discussions/123'}
    })
    assert_equal 'https://github.com/owner/repo/discussions/123', event.html_url
  end

  test "DiscussionCommentEvent action_text for created" do
    event = Event.new(event_type: 'DiscussionCommentEvent', payload: {'action' => 'created'})
    assert_equal 'created a comment on a discussion on', event.action_text
  end

  test "DiscussionCommentEvent action_text for deleted" do
    event = Event.new(event_type: 'DiscussionCommentEvent', payload: {'action' => 'deleted'})
    assert_equal 'deleted a comment on a discussion on', event.action_text
  end

  test "DiscussionCommentEvent html_url" do
    event = Event.new(event_type: 'DiscussionCommentEvent', payload: {
      'comment' => {'html_url' => 'https://github.com/owner/repo/discussions/123#discussioncomment-456'}
    })
    assert_equal 'https://github.com/owner/repo/discussions/123#discussioncomment-456', event.html_url
  end

  test "title uses the repository name string" do
    event = Event.new(event_type: 'WatchEvent', actor: 'alice', repository: 'owner/repo')

    assert_equal 'alice starred owner/repo', event.title
  end

  test "title reads as a sentence for repository creation, delete and push events" do
    created = Event.new(event_type: 'CreateEvent', actor: 'alice', repository: 'owner/repo', payload: { 'ref_type' => 'repository' })
    deleted = Event.new(event_type: 'DeleteEvent', actor: 'alice', repository: 'owner/repo', payload: { 'ref_type' => 'branch' })
    pushed = Event.new(event_type: 'PushEvent', actor: 'alice', repository: 'owner/repo', payload: { 'size' => 2, 'ref' => 'refs/heads/main' })

    assert_equal 'alice created a repository: owner/repo', created.title
    assert_equal 'alice deleted a branch on owner/repo', deleted.title
    assert_equal 'alice pushed 2 commits to main on owner/repo', pushed.title
  end

  test "html_url uses the repository name string for repository urls" do
    event = Event.new(event_type: 'WatchEvent', repository: 'owner/repo')

    assert_equal 'https://github.com/owner/repo/stargazers', event.html_url
  end

  test "html_url links repository creation events to the repository" do
    event = Event.new(event_type: 'CreateEvent', repository: 'owner/repo', payload: { 'ref_type' => 'repository', 'ref' => nil })

    assert_equal 'https://github.com/owner/repo', event.html_url
  end

  test "format_event extracts fields from event json" do
    event_json = {
      'id' => '12345',
      'actor' => {'login' => 'testuser'},
      'type' => 'PushEvent',
      'repo' => {'name' => 'owner/repo'},
      'payload' => {'commits' => []},
      'created_at' => '2025-01-01T00:00:00Z'
    }
    result = Event.format_event(event_json)

    assert_equal '12345', result[:id]
    assert_equal 'testuser', result[:actor]
    assert_equal 'PushEvent', result[:event_type]
    assert_equal 'owner/repo', result[:repository]
    assert_equal 'owner', result[:owner]
  end

  test "format_event handles nil repo name" do
    event_json = {
      'id' => '12345',
      'actor' => {'login' => 'testuser'},
      'type' => 'PushEvent',
      'repo' => {'name' => nil},
      'payload' => {},
      'created_at' => '2025-01-01T00:00:00Z'
    }
    result = Event.format_event(event_json)

    assert_nil result[:repository]
    assert_nil result[:owner]
  end

  test "format_event handles missing repo key" do
    event_json = {
      'id' => '12345',
      'actor' => {'login' => 'testuser'},
      'type' => 'PushEvent',
      'payload' => {},
      'created_at' => '2025-01-01T00:00:00Z'
    }
    result = Event.format_event(event_json)

    assert_nil result[:repository]
    assert_nil result[:owner]
  end
end
