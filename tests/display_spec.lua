require("plenary.async").tests.add_to_env()
local config = require("quicker.config")
local test_util = require("tests.test_util")

local sleep = require("plenary.async.util").sleep

a.describe("display", function()
  after_each(function()
    test_util.reset_editor()
  end)

  it("renders quickfix items", function()
    vim.fn.setqflist({
      {
        bufnr = vim.fn.bufadd("README.md"),
        text = "text",
        lnum = 5,
        valid = 1,
      },
      {
        filename = "README.md",
        text = "text",
        lnum = 10,
        col = 0,
        end_col = 4,
        nr = 3,
        type = "E",
        valid = 1,
      },
      {
        module = "mod",
        bufnr = vim.fn.bufadd("README.md"),
        text = "text",
        valid = 1,
      },
      {
        bufnr = vim.fn.bufadd("README.md"),
        text = "text",
        valid = 0,
      },
      {
        bufnr = vim.fn.bufadd("README.md"),
        lnum = 1,
        text = "",
        valid = 0,
      },
    })
    vim.cmd.copen()
    test_util.assert_snapshot(0, "display_1")
  end)

  a.it("truncates long filenames", function()
    config.max_filename_width = function()
      return 10
    end
    local bufnr = vim.fn.bufadd(test_util.make_tmp_file(string.rep("f", 10) .. ".txt", 10))
    vim.fn.setqflist({
      {
        bufnr = bufnr,
        text = "text",
        lnum = 5,
        valid = 1,
      },
    })
    vim.cmd.copen()
    -- Wait for highlights to be applied
    sleep(50)
    test_util.assert_snapshot(0, "display_long_1")
  end)

  a.it("renders minimal line when no filenames in results", function()
    vim.fn.setqflist({
      {
        text = "text",
      },
    })
    vim.cmd.copen()
    -- Wait for highlights to be applied
    sleep(50)
    test_util.assert_snapshot(0, "display_minimal_1")
  end)

  a.it("leaves a list alone that changed before its virtual text was added", function()
    local bufnr = vim.fn.bufadd(test_util.make_tmp_file("changed.txt", 10))
    vim.v.errmsg = ""
    vim.fn.setqflist({
      {
        bufnr = bufnr,
        text = "text",
        lnum = 1,
        valid = 1,
      },
    })
    vim.cmd.copen()
    -- Emptied before the scheduled virtual text runs
    vim.fn.setqflist({})
    sleep(50)
    assert.equals("", vim.v.errmsg)
  end)

  a.it("sets signs for diagnostics", function()
    local bufnr = vim.fn.bufadd(test_util.make_tmp_file("sign_test.txt", 10))
    vim.fn.setqflist({
      {
        bufnr = bufnr,
        text = "text",
        lnum = 1,
        type = "E",
        valid = 1,
      },
      {
        bufnr = bufnr,
        text = "text",
        lnum = 2,
        type = "W",
        valid = 1,
      },
      {
        bufnr = bufnr,
        text = "text",
        lnum = 3,
        type = "I",
        valid = 1,
      },
      {
        bufnr = bufnr,
        text = "text",
        lnum = 4,
        type = "H",
        valid = 1,
      },
      {
        bufnr = bufnr,
        text = "text",
        lnum = 5,
        type = "N",
        valid = 1,
      },
    })
    vim.cmd.copen()

    -- Wait for highlights to be applied
    sleep(50)
    local ns = vim.api.nvim_create_namespace("quicker_highlights")
    local marks = vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { type = "sign" })
    assert.equals(5, #marks)
    local expected = {
      { "DiagnosticSignError", config.type_icons.E },
      { "DiagnosticSignWarn", config.type_icons.W },
      { "DiagnosticSignInfo", config.type_icons.I },
      { "DiagnosticSignHint", config.type_icons.H },
      { "DiagnosticSignHint", config.type_icons.N },
    }
    for i, mark_data in ipairs(marks) do
      local extmark_id, row = mark_data[1], mark_data[2]
      local mark = vim.api.nvim_buf_get_extmark_by_id(0, ns, extmark_id, { details = true })
      local hl_group, icon = unpack(expected[i])
      assert.equals(i - 1, row)
      assert.equals(hl_group, mark[3].sign_hl_group)
      assert.equals(icon, mark[3].sign_text)
    end
  end)

  a.it("sanitizes newlines and carriage returns in quickfix text and virtual text", function()
    local quicker = require("quicker")
    local display = require("quicker.display")
    local file = test_util.make_tmp_file("multiline_diag.txt", {
      "import os",
      "",
      "b = a",
    })
    local bufnr = vim.fn.bufadd(file)
    vim.fn.setqflist({
      {
        bufnr = bufnr,
        text = "Unused import\nLine two\n",
        lnum = 1,
        type = "E",
        valid = 1,
      },
      {
        bufnr = bufnr,
        text = "Undefined name\r\nMore details\r\n",
        lnum = 3,
        type = "W",
        valid = 1,
      },
    })
    vim.cmd.copen()
    sleep(50)

    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    assert.equals(2, #lines)
    assert.equals(
      "Unused import Line two",
      lines[1]:sub(lines[1]:find(display.EM_QUAD, 1, true) + display.EM_QUAD_LEN)
    )
    assert.equals(
      "Undefined name More details",
      lines[2]:sub(lines[2]:find(display.EM_QUAD, 1, true) + display.EM_QUAD_LEN)
    )

    quicker.expand()
    local ns = vim.api.nvim_create_namespace("quicker_highlights")
    local function get_virt_texts()
      local virt_texts = {}
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
        if mark[4].virt_text then
          table.insert(virt_texts, mark[4].virt_text[1][1])
        end
      end
      return virt_texts
    end
    vim.wait(1000, function()
      return #get_virt_texts() == 2
    end)
    assert.are.same({ "Unused import Line two", "Undefined name More details" }, get_virt_texts())

    quicker.collapse()
    vim.wait(1000, function()
      return #get_virt_texts() == 2
    end)
    assert.are.same({ "Unused import Line two", "Undefined name More details" }, get_virt_texts())
  end)
end)
