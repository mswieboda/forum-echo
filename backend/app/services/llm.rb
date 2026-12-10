# The Groq and mock clients arrive in E6. A blank key means the app runs end to end on the mock.
module Llm
  def self.provider(api_key: ENV["GROQ_API_KEY"])
    api_key.present? ? "groq" : "mock"
  end
end
