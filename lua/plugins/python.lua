return {
  -- Desactivar que Mason instale pyright
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        pyright = {
          mason = false, -- ← esto es lo importante
        },
      },
    },
  },
}
