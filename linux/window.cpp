/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

#include "../core/gclo.h"
#include <QApplication>
#include <QComboBox>
#include <QFileDialog>
#include <QFormLayout>
#include <QHBoxLayout>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLabel>
#include <QLineEdit>
#include <QListWidget>
#include <QPlainTextEdit>
#include <QPushButton>
#include <QTimer>
#include <chrono>
#include <future>

namespace
{
thread_local QByteArray response;



/*******************************************************************************
 ** Copy the borrowed reply before returning to managed code.
 *******************************************************************************/
void receive(const char* text)
{
   response = text;
}



/*******************************************************************************
 ** One window retains one listing. No network or filesystem operation runs
 ** on the event loop.
 *******************************************************************************/
class Workspace final : public QWidget
{
   gclo_run run_;
   gclo_cancel cancel_;
   QComboBox forge_;
   QLineEdit server_;
   QLineEdit organization_;
   QLineEdit token_;
   QLineEdit directory_;
   QListWidget repositories_;
   QPushButton load_{"&Load repositories"};
   QPushButton browse_{"&Browse…"};
   QPushButton sync_{"&Sync selected"};
   QPushButton stop_{"&Cancel"};
   QPlainTextEdit status_{"Choose a service and enter a read-only token."};
   std::future<QByteArray> job_;
   QTimer completion_;
   QTimer cancellation_;
   bool listing_ = false;



   /*******************************************************************************
    ** Freeze inputs until the operation returns. Never pair old rows with new data.
    *******************************************************************************/
   void set_busy(bool busy)
   {
      forge_.setEnabled(!busy);
      server_.setEnabled(!busy);
      organization_.setEnabled(!busy);
      token_.setEnabled(!busy && forge_.currentIndex() > 0);
      directory_.setEnabled(!busy);
      browse_.setEnabled(!busy);
      load_.setEnabled(!busy && forge_.currentIndex() > 0);
      repositories_.setEnabled(!busy);
      sync_.setEnabled(!busy && repositories_.count() > 0);
      stop_.setEnabled(busy);
   }



   /*******************************************************************************
    ** Release the old session when the destination or login changes.
    *******************************************************************************/
   void reset()
   {
      run_(GCLO_RESET, "", "", "", receive);
      repositories_.clear();
      sync_.setEnabled(false);
      status_.setPlainText("Load repositories to choose what to sync.");
   }



   /*******************************************************************************
    ** Capture each input on the UI thread before handing control to the engine.
    *******************************************************************************/
   void start(bool listing)
   {
      QJsonArray rows;
      for(int i = 0; i < repositories_.count(); ++i)
      {
         if(repositories_.item(i)->checkState() == Qt::Checked)
         {
            rows.append(i);
         }
      }
      if(listing && forge_.currentIndex() == 2 && server_.text().trimmed().isEmpty())
      {
         status_.setPlainText("Enter the HTTPS address of the Gitea server.");
         return;
      }
      if(!listing && (rows.empty() || directory_.text().isEmpty()))
      {
         status_.setPlainText("Choose a folder and check at least one repository.");
         return;
      }

      listing_ = listing;
      if(listing)
      {
         reset();
      }
      const auto first = (listing ? organization_.text() : directory_.text()).toUtf8();
      const auto second = listing ? (forge_.currentIndex() == 1 ? QByteArray("github") : "gitea:" + server_.text().trimmed().toUtf8()) : QJsonDocument(rows).toJson(QJsonDocument::Compact);
      const auto secret = listing ? token_.text().toUtf8() : QByteArray();
      if(first.contains('\0') || second.contains('\0') || secret.contains('\0'))
      {
         status_.setPlainText("Remove embedded null characters.");
         return;
      }
      set_busy(true);
      status_.setPlainText(listing ? "Loading repositories…" : "Syncing selected repositories…");
      try
      {
         job_ = std::async(std::launch::async, [run = run_, listing, first, second, secret]
                           {
         run(listing ? GCLO_LIST : GCLO_SYNC, first.constData(), second.constData(), secret.constData(), receive);
         return (response); });
         completion_.start(30);
      }
      catch(const std::system_error&)
      {
         status_.setPlainText("Could not start a worker. Try again.");
         set_busy(false);
      }
   }



   /*******************************************************************************
    ** Display server text as plain list items, preserving the engine's row order.
    *******************************************************************************/
   void finish()
   {
      if(!job_.valid() || job_.wait_for(std::chrono::milliseconds(0)) != std::future_status::ready)
      {
         return;
      }
      completion_.stop();
      cancellation_.stop();
      const auto data = job_.get();
      const auto document = QJsonDocument::fromJson(data);
      if(listing_ && document.isArray())
      {
         const auto names = document.array();
         for(const auto& name : names)
         {
            auto* item = new QListWidgetItem(name.toString(), &repositories_);
            item->setCheckState(Qt::Checked);
         }
         status_.setPlainText(QString("%1 repositories. Uncheck any you want to skip.").arg(names.size()));
      }
      else
      {
         status_.setPlainText(QString::fromUtf8(data));
      }
      set_busy(false);
   }



 public:
   /*******************************************************************************
    ** Keep keyboard shortcuts and accessible field names with the native controls.
    *******************************************************************************/
   Workspace(gclo_run run, gclo_cancel cancel)
      : run_(run), cancel_(cancel)
   {
      organization_.setObjectName("organization");
      token_.setObjectName("token");
      directory_.setObjectName("target");
      sync_.setObjectName("sync");
      load_.setObjectName("load");
      stop_.setObjectName("cancel");
      server_.setObjectName("server");
      status_.setObjectName("status");
      setWindowTitle("gclo — Quick Sync");
      resize(760, 660);
      setWindowIcon(QIcon(":/gclo.ico"));
      auto* layout = new QFormLayout(this);
      layout->setContentsMargins(24, 18, 24, 20);
      layout->setVerticalSpacing(10);
      layout->setHorizontalSpacing(18);
      auto* title = new QHBoxLayout();
      auto* logo = new QLabel();
      logo->setPixmap(windowIcon().pixmap(44));
      title->addWidget(logo);
      title->addWidget(new QLabel("<h2>gclo &nbsp; Quick Sync</h2>"));
      title->addStretch();
      layout->addRow(title);
      layout->setFieldGrowthPolicy(QFormLayout::AllNonFixedFieldsGrow);
      forge_.addItems({"Choose a service", "GitHub", "Gitea / Forgejo"});
      token_.setEnabled(false);
      token_.setEchoMode(QLineEdit::Password);
      server_.setPlaceholderText("https://git.example.org");
      status_.setAccessibleName("Sync status");
      status_.setReadOnly(true);
      status_.setMaximumHeight(100);
      layout->addRow("S&ervice", &forge_);
      layout->addRow("Server &address", &server_);
      layout->setRowVisible(&server_, false);
      layout->addRow("&Organization or account", &organization_);
      layout->addRow("Access &token", &token_);
      auto* connect_row = new QHBoxLayout();
      connect_row->addStretch();
      connect_row->addWidget(&load_);
      layout->addRow(connect_row);
      layout->addRow("&Repositories", &repositories_);
      auto* destination = new QHBoxLayout();
      destination->addWidget(&directory_);
      destination->addWidget(&browse_);
      auto* folder = new QLabel("Target &folder");
      folder->setBuddy(&directory_);
      layout->addRow(folder, destination);
      layout->addRow(&status_);
      auto* actions = new QHBoxLayout();
      actions->addStretch();
      actions->addWidget(&stop_);
      actions->addWidget(&sync_);
      layout->addRow(actions);
      repositories_.setSpacing(3);
      sync_.setMinimumWidth(160);
      set_busy(false);
      connect(&forge_, &QComboBox::currentIndexChanged, this, [this, layout](int index)
              {
         token_.clear();
         server_.clear();
         organization_.clear();
         reset();
         layout->setRowVisible(&server_, index == 2);
         set_busy(false); });
      connect(&server_, &QLineEdit::textChanged, this, [this]
              {
         token_.clear();
         reset(); });
      connect(&token_, &QLineEdit::textChanged, this, &Workspace::reset);
      connect(&organization_, &QLineEdit::textChanged, this, &Workspace::reset);
      connect(&browse_, &QPushButton::clicked, this, [this]
              {
         const auto path = QFileDialog::getExistingDirectory(this, "Choose target", directory_.text());
         if(!path.isEmpty())
         {
            directory_.setText(path);
         } });
      connect(&load_, &QPushButton::clicked, this, [this]
              { start(true); });
      connect(&sync_, &QPushButton::clicked, this, [this]
              { start(false); });
      connect(&completion_, &QTimer::timeout, this, &Workspace::finish);
      connect(&cancellation_, &QTimer::timeout, this, cancel_);
      connect(&stop_, &QPushButton::clicked, this, [this]
              {
         status_.setPlainText("Canceling…");
         cancel_();
         cancellation_.start(100); });
   }



   /*******************************************************************************
    ** Wait for the worker before the borrowed callbacks go out of scope.
    *******************************************************************************/
   ~Workspace() override
   {
      while(job_.valid() && job_.wait_for(std::chrono::milliseconds(20)) != std::future_status::ready)
      {
         cancel_();
      }
   }
};
}



/*******************************************************************************
 ** Validate the ABI before creating a window or accepting any credentials.
 *******************************************************************************/
extern "C" int32_t gclo_window_v1(int32_t version, gclo_run run, gclo_cancel cancel)
{
   if(version != 1 || !run || !cancel)
   {
      return (2);
   }
   int argc = 1;
   char name[] = "gclo";
   char* argv[] = {name, nullptr};
   QApplication app(argc, argv);
   Workspace window(run, cancel);
   window.show();
   return (QApplication::exec());
}
