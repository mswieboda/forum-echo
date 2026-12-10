# Sample of AI Claude Agent Prompts

While planning design, coding language and decision questions regarding the initial planning of the app and architecture, based off my original draft and plan:

Initial decisions prompt:
````
  - D1: the choice for most of the backend should be Ruby-based, not python based. so likely latest stable Rails API + background jobs either in rails or in sidekiq if necessary. are there Ruby alternatives to FastEmbed or PCA/UMAP etc? I would prefer Ruby as I know that language best, but if we need a Python script or very small portion or microservice to call instead then we can minimize that, since I am not completely up-to-date with my Python skills. TypeScript or JavaScript is a good alternative if not as easily accessible from Ruby. Determining this first is a main priority in our current convo, before starting anything.
  - expect the work to take longer than 3 hours, instead of the suggested "couple hours or less" since that is probably unrealizable for the size of this project
  - D2: we will use Groq as the LLM
  - D3: I don't understand the difference between PCA and UMAP, suggest the simpliest approach that's easy to set up and execute fairly quickly and easiest to understand
  - D4: if the forum-data snapshot is the initial raw data, then yes I think we might as well commit that, unless you think it's unnecessary then we can include that later as a nice-to-have if you think it's not needed
  - D5: for the A/B evaluation, do not evalute it, we will simply display both A and B results and offer no analysis between them, which should make it much simpler to implement
  - D6: yes, let's do a very simple React app to kick off the data fetch, and a generate summaries button, and then display the results in 2 different side-by-side rendered markdown inside the React app. Initially to interate, we can render the raw Markdown blocks to start with

  the fact the MVP is 2h45min about, is fine, I expect this to take longer than 3 hours, maybe up to 5 hours based on my abscence in experience for RAG LLM integration, so it might take longer for me, even with AI assistance since i will need to know how every system works and explain it, as well as review the code

  let's discuss these one-by-one before we update the doc, so that we get the details figured out first
  ````

Additional decisions:
````
❯ - do you think for informers it's better to use the more recommended Python service of FastAPI + fastembed? maybe that's better than reinventing the wheel with Ruby impl of informers or whatever this service is, etc.
  - D1: i do prefer Rails with the above chart for backend, and instead using FastEmbed from python as opposed to fully Ruby
  - yes, let's use what Rails has for jobs and queues being Solid Queue since it's built-in
  - D3: let's use PCA then in Ruby, seems a lot simpler to understand and explain and implement
  - do we still need to do the 15-min test with Ruby with these decisions i've made above?
  - D1: use Rspec not minitest, and use the suggested bge-base embedding model, if that applies to Python, or whatever we need to use for Python for the embedding model and what you suggest

  confirm with these choices if there is anything else we need to address before we modify the existing plan (which i've moved to docs/PLAN_EPICS.md
````

