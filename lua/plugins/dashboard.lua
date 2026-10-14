return {
  {
    "folke/snacks.nvim",
    opts = {
      dashboard = {
        preset = {
          header = [[
 ▄▄▄          ▄▄██    ██ ▄█▀ ▓ ▄▄██   ██▒███    ██▓  ▓█▄▄██      ▄▄██  
▒▄▀ █▄     ▒ ▀   ▒    ██▄█▒  ▓█   ▀  ▓██░  ██▒ ▓▐█▒ ▓██▒  ██▓ ▒ ▀   ▒  
▒██  ▀█▄   ░ ▓██▄    ▓███▄░  ▒█ █    ▓██░ ██▓▒ ▒ █▒ ▒██░  ██▒ ░ ▓██▄   
░▄█▄▄▄▄██    ▒   ▄█▓ ▓██ █▄  ▒▓█  ▄  ▒▄ ▄█▒▓ ▒ ░▐ ░ ▒██  ▄▀▒░   ▒   ▄█▓
 ▓█   ▓██▒ ▓███▄▄▀▒▒ ▒▄█▓ █▄ ░▒████▒ ▒██▒ ░  ░ ░▐█░ ░ █▀▀ ▓▒░ ▓███▄▄▀▒▒
 ▒▒   ▓▒█░ ▒ ▒▓▒ ▒ ░ ▒ ▒▒ ▓▒ ░░ ▒░ ░ ▒▓▒░ ░  ░ ░▓   ░ ▒░▓░▓░  ▒ ▒▓▒ ▒ ░
  ▒   ▒▒ ░ ░ ░▒  ░ ░ ░ ░▒ ▒░  ░ ░  ░ ░▒ ░       ▒ ░   ░ ▒ ▒░  ░ ░▒  ░ ░
  ░   ▒    ░  ░  ░   ░ ░░ ░     ░    ░░         ▒ ░ ░ ░ ░ ▒   ░  ░  ░  
      ░  ░       ░   ░  ░       ░  ░            ░       ░ ░         ░  
          ]],
        },
        sections = {
          { section = "header" },
          { section = "keys", gap = 1, padding = 1 },
          { section = "startup" },
          {
            section = "terminal",
            random = 10,
cmd = "pokemon-colorscripts -n zygarde -f complete --no-title; sleep .1",
            pane = 2,
            indent = 2,
            height = 30,
          },
        },
      },
    },
  },
}
