module Oba
  module CLI
    autoload :UI, "oba/cli/ui"
    %i[TextPrompt ChoicePrompt YesPrompt].each { autoload it, "oba/cli/prompt" }
    autoload :Main, "oba/cli/main"
    autoload :New, "oba/cli/new"
    autoload :Add, "oba/cli/add"
    autoload :Dev, "oba/cli/dev"
    autoload :Frontend, "oba/cli/frontend"
    autoload :Processes, "oba/cli/processes"
  end
end
