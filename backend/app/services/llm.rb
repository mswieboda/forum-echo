# A blank GROQ_API_KEY means the app runs end to end on the mock LLM.
module Llm
  def self.provider(api_key: ENV["GROQ_API_KEY"])
    api_key.present? ? "groq" : "mock"
  end

  def self.client(api_key: ENV["GROQ_API_KEY"])
    provider(api_key: api_key) == "groq" ? GroqClient.new(api_key: api_key) : MockClient.new
  end
end
