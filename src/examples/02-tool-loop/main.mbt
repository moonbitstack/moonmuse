///|
/// The tool loop against a scripted provider: the model asks for a sum, the tool runs, the
/// answer goes back, and the model's second reply closes the turn.
async fn main {
  let provider = @fake.Fake::new([
    @moonmuse.Reply::new(
      @moonmuse.Message::new(@moonmuse.Role::Assistant, [
        @moonmuse.Part::call("c1", "add", { "a": 2, "b": 40 }),
      ]),
      finish=@moonmuse.Finish::Calls,
    ),
    @moonmuse.Reply::new(@moonmuse.Message::assistant("The sum is 42.")),
  ])
  let tools = @toolbox.Toolbox::new()
  tools.add(@moonmuse.Tool::new("add", "Add two integers"), args => {
    let a = @moonjson.get_int(args, "a").unwrap_or(0)
    let b = @moonjson.get_int(args, "b").unwrap_or(0)
    (a + b).to_string()
  })
  let reply = @toolbox.run(
    provider,
    @moonmuse.Request::new("fake", [@moonmuse.Message::user("What is 2 + 40?")]),
    tools,
  )
  println(reply.text())
  println("provider calls: " + provider.hits().to_string())
}
