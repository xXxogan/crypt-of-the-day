from django.urls import path

from . import views
from .accounts import views as account_views

urlpatterns = [
    path("healthz", views.health),
    path("api/auth/login", account_views.login),
    path("api/auth/refresh", account_views.refresh),
    path("api/auth/logout", account_views.logout),
    path("api/auth/policy", account_views.registration_policy),
    path("api/auth/register/start", account_views.register_start),
    path("api/auth/register/resend", account_views.register_resend),
    path("api/auth/register/confirm", account_views.register_confirm),
    path("api/day", views.daily_challenge),
    path("api/attempts", views.attempts),
    path("api/runs", views.submit_run),
    path("api/runs/<int:run_id>/grave", views.run_grave),
    path("api/runs/<int:run_id>/replay", views.run_replay),
    path("api/graves", views.floor_graves),
    path("api/leaderboard", views.leaderboard),
]
