return {
  {
    "folke/snacks.nvim",
    opts = {
      picker = {
        sources = {
          projects = {
            -- Carpetas donde buscar proyectos
            dev = {
              "~/AskepiosVault",           -- la que se ve en tus capturas
              "~/",                       -- todo el home (por si acaso)
              "~/Documents",
              "~/code",
              "~/proyectos",
              "~/university",
              "~/uni",
              "~/Codes",
            },
            -- Qué se considera un proyecto
            patterns = {
              ".git",
              "package.json",
              "Cargo.toml",
              "pyproject.toml",
              "requirements.txt",
              "Makefile",
              "CMakeLists.txt",
            },
          },
        },
      },
    },
  },
}
