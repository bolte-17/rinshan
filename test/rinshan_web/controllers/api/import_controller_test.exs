defmodule RinshanWeb.API.ImportControllerTest do
  use RinshanWeb.ConnCase, async: true
  use Oban.Testing, repo: Rinshan.Repo

  alias Rinshan.Records.Sheets.ImportWorker

  defp token, do: Application.get_env(:rinshan, :api_auth)[:token]

  defp authed_conn(conn) do
    conn
    |> put_req_header("authorization", "Bearer #{token()}")
    |> put_req_header("accept", "application/json")
  end

  describe "POST /api/imports" do
    test "returns 401 without an authorization header", %{conn: conn} do
      conn =
        conn
        |> put_req_header("accept", "application/json")
        |> post(~p"/api/imports")

      assert json_response(conn, 401)
      assert all_enqueued(worker: ImportWorker) == []
    end

    test "returns 401 with an invalid token", %{conn: conn} do
      conn =
        conn
        |> put_req_header("authorization", "Bearer wrong-token")
        |> post(~p"/api/imports")

      assert json_response(conn, 401)
      assert all_enqueued(worker: ImportWorker) == []
    end

    test "enqueues a gated tick and returns 202", %{conn: conn} do
      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/imports")

      assert %{"data" => %{"status" => status, "job_id" => job_id}} = json_response(conn, 202)
      assert status in ["queued", "coalesced"]

      assert [job] = all_enqueued(worker: ImportWorker)
      assert job.id == job_id
      assert job.args == %{"gated" => true}
      assert job.queue == "imports"
      assert "external" in job.tags
    end

    test "repeat calls within the coalescing window collapse to one job", %{conn: conn} do
      first =
        conn
        |> authed_conn()
        |> post(~p"/api/imports")

      assert %{"data" => %{"job_id" => first_id}} = json_response(first, 202)

      second =
        build_conn()
        |> authed_conn()
        |> post(~p"/api/imports")

      assert %{"data" => %{"job_id" => second_id}} = json_response(second, 202)
      assert second_id == first_id
      assert [^first_id] = Enum.map(all_enqueued(worker: ImportWorker), & &1.id)
    end
  end
end
