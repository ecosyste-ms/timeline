require 'test_helper'

class EventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @event = Event.create({"id"=>19885440325,
      "actor"=>"Zahabul",
      "event_type"=>"CreateEvent",
      "repository"=>"Zahabul/humescores",
      "owner"=>"Zahabul",
      "payload"=>{"ref"=>"main", "ref_type"=>"branch", "master_branch"=>"main", "description"=>nil, "pusher_type"=>"user"},
      "created_at"=>Time.now})

    @discussion_event = Event.create({"id"=>19885440326,
      "actor"=>"testuser",
      "event_type"=>"DiscussionEvent",
      "repository"=>"testuser/testrepo",
      "owner"=>"testuser",
      "payload"=>{
        "action"=>"created",
        "discussion"=>{
          "title"=>"Test Discussion",
          "body"=>"This is a test discussion",
          "html_url"=>"https://github.com/testuser/testrepo/discussions/1"
        }
      },
      "created_at"=>Time.now})
  end

  test 'should get index' do
    get events_url
    assert_response :success
    assert_template 'events/index'
  end

  test 'renders show' do
    get event_path("Zahabul/humescores")
    assert_response :success
    assert_template 'events/show'
  end

  test 'renders show for repository names containing a dot' do
    dotted_event = Event.create({"id"=>19885440328,
      "actor"=>"vercel",
      "event_type"=>"CreateEvent",
      "repository"=>"vercel/next.js",
      "owner"=>"vercel",
      "payload"=>{"ref"=>"canary", "ref_type"=>"branch", "master_branch"=>"canary", "description"=>nil, "pusher_type"=>"user"},
      "created_at"=>Time.now})

    get "/events/vercel/next.js"
    assert_response :success
    assert_template 'events/show'
    assert_equal 'vercel/next.js', assigns(:repository)
    assert_includes assigns(:events), dotted_event

    link = css_select('head link[rel="alternate"][type="application/atom+xml"]').sole
    assert_includes link['href'], '/events/vercel/next.js.atom'

    get link['href']
    assert_response :success
    assert_equal 'application/atom+xml', response.media_type
  end

  test 'redirects to show' do
    get events_url(id: 'Zahabul/humescores')
    assert_response :redirect
  end

  test 'renders 404 for unknown repo' do
    assert_raises(ActiveRecord::RecordNotFound) do
      get event_path("foo/bar")
    end
  end

  test 'renders user events' do
    get user_path("Zahabul")
    assert_response :success
    assert_template 'events/user'
  end

  test 'hidden user is not available' do
    HiddenUser.create!(login: "zahabul")

    assert_raises(ActiveRecord::RecordNotFound) do
      get user_path("ZAHABUL")
    end
  end

  test 'index excludes hidden user events' do
    HiddenUser.create!(login: "zahabul")

    get events_url

    assert_not_includes assigns(:events), @event
    assert_includes assigns(:events), @discussion_event
  end

  test 'renders user events with year parameter' do
    get user_path("Zahabul", year: 2024)
    assert_response :success
  end

  test 'renders user events with event_type parameter' do
    get user_path("Zahabul", event_type: 'CreateEvent')
    assert_response :success
  end

  test 'renders user events with before parameter' do
    get user_path("Zahabul", before: @event.id)
    assert_response :success
  end

  test 'index with event_type parameter' do
    get events_url(event_type: 'CreateEvent')
    assert_response :success
  end

  test 'index with before parameter' do
    get events_url(before: @event.id)
    assert_response :success
  end

  test 'index with after parameter' do
    get events_url(after: @event.id)
    assert_response :success
  end

  test 'show with year parameter' do
    get event_path("Zahabul/humescores", year: 2024)
    assert_response :success
  end

  test 'show with event_type parameter' do
    get event_path("Zahabul/humescores", event_type: 'CreateEvent')
    assert_response :success
  end

  test 'show with before parameter' do
    get event_path("Zahabul/humescores", before: @event.id)
    assert_response :success
  end

  test 'index loads events in controller' do
    get events_url
    assert assigns(:events).loaded?
  end

  test 'show loads events in controller' do
    get event_path("Zahabul/humescores")
    assert assigns(:events).loaded?
  end

  test 'user loads events in controller' do
    get user_path("Zahabul")
    assert assigns(:events).loaded?
  end

  test 'renders user events with DiscussionEvent' do
    get user_path("testuser")
    assert_response :success
    assert_template 'events/user'
  end

  test 'index with DiscussionEvent type parameter' do
    get events_url(event_type: 'DiscussionEvent')
    assert_response :success
  end

  test 'renders user events with DiscussionCommentEvent' do
    discussion_comment_event = Event.create({"id"=>19885440327,
      "actor"=>"testuser2",
      "event_type"=>"DiscussionCommentEvent",
      "repository"=>"testuser2/testrepo",
      "owner"=>"testuser2",
      "payload"=>{
        "action"=>"created",
        "comment"=>{
          "body"=>"This is a test comment on a discussion",
          "html_url"=>"https://github.com/testuser2/testrepo/discussions/1#discussioncomment-123"
        }
      },
      "created_at"=>Time.now})

    get user_path("testuser2")
    assert_response :success
    assert_template 'events/user'
  end

  test 'index links and renders an atom feed without pagination cursors' do
    get events_url(event_type: 'CreateEvent', before: @event.id)

    assert_response :success
    link = css_select('head link[rel="alternate"][type="application/atom+xml"]').sole
    assert_includes link['href'], 'event_type=CreateEvent'
    assert_not_includes link['href'], 'before='

    get link['href']

    assert_response :success
    assert_equal 'application/atom+xml', response.media_type
    feed = Nokogiri::XML(response.body) { |config| config.strict }
    namespaces = { 'a' => 'http://www.w3.org/2005/Atom' }
    entries = feed.xpath('/a:feed/a:entry', namespaces)

    assert_equal ['Recent Create Events'], feed.xpath('/a:feed/a:title', namespaces).map(&:text)
    assert_equal ['Zahabul created a branch on Zahabul/humescores'], entries.map { |entry| entry.at_xpath('a:title', namespaces).text }
    assert_equal ["tag:timeline.ecosyste.ms,2022:events/#{@event.id}"], entries.map { |entry| entry.at_xpath('a:id', namespaces).text }
    assert_equal ['https://github.com/Zahabul/humescores/tree/main'], entries.map { |entry| entry.at_xpath('a:link', namespaces)['href'] }
  end

  test 'repository events link and render an atom feed' do
    get event_path('Zahabul/humescores', event_type: 'CreateEvent', before: @event.id)

    assert_response :success
    link = css_select('head link[rel="alternate"][type="application/atom+xml"]').sole
    assert_includes link['href'], 'event_type=CreateEvent'
    assert_not_includes link['href'], 'before='

    get link['href']

    assert_response :success
    feed = Nokogiri::XML(response.body) { |config| config.strict }
    namespaces = { 'a' => 'http://www.w3.org/2005/Atom' }

    assert_equal ["Zahabul/humescores events in #{Time.now.year}"], feed.xpath('/a:feed/a:title', namespaces).map(&:text)
    assert_equal ['Zahabul created a branch on Zahabul/humescores'], feed.xpath('/a:feed/a:entry/a:title', namespaces).map(&:text)
  end

  test 'user events link and render an atom feed' do
    get user_path('Zahabul', event_type: 'CreateEvent', before: @event.id)

    assert_response :success
    link = css_select('head link[rel="alternate"][type="application/atom+xml"]').sole
    assert_includes link['href'], 'event_type=CreateEvent'
    assert_not_includes link['href'], 'before='

    get link['href']

    assert_response :success
    feed = Nokogiri::XML(response.body) { |config| config.strict }
    namespaces = { 'a' => 'http://www.w3.org/2005/Atom' }

    assert_equal ["Zahabul events in #{Time.now.year}"], feed.xpath('/a:feed/a:title', namespaces).map(&:text)
    assert_equal ['Zahabul created a branch on Zahabul/humescores'], feed.xpath('/a:feed/a:entry/a:title', namespaces).map(&:text)
  end
end
