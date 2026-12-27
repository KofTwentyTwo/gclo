/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

#include "../core/gclo.h"
#include <QApplication>
#include <QComboBox>
#include <QLineEdit>
#include <QListWidget>
#include <QPlainTextEdit>
#include <QPushButton>
#include <QTimer>
#include <atomic>

namespace
{
std::atomic<bool> canceled{false};
std::atomic<bool> reset{false};


/*******************************************************************************
 ** Return a fixed listing and confirm that only the second descriptor is sent.
 *******************************************************************************/
void fixture(int32_t kind, const char* first, const char* second, const char* third, gclo_reply reply)
{
   if(kind == GCLO_RESET)
   {
      reset = true;
      reply("");
   }
   else if(kind == GCLO_LIST && QByteArray(first) == "contoso" && QByteArray(second) == "github" && QByteArray(third) == "fixture")
   {
      reply(R"(["archive-tools","customer-portal"])");
   }
   else if(kind == GCLO_LIST && QByteArray(second) == "gitea:https://example.org" && QByteArray(third) == "other")
   {
      canceled.wait(false);
      reply("Canceled.");
   }
   else if(kind == GCLO_SYNC && QByteArray(first) == "/tmp/contoso" && QByteArray(second) == "[1]" && QByteArray(third).isEmpty())
   {
      reply("Done");
   }
   else
   {
      reply("");
   }
}



/*******************************************************************************
 ** Drive the public controls only after the previous operation finishes.
 *******************************************************************************/
void exercise()
{
   QWidget* window = QApplication::activeWindow();
   if(!window)
   {
      QTimer::singleShot(10, exercise);
      return;
   }
   auto* source = window->findChild<QComboBox*>();
   auto* token = window->findChild<QLineEdit*>("token");
   auto* rows = window->findChild<QListWidget*>();
   auto* sync = window->findChild<QPushButton*>("sync");
   auto* load = window->findChild<QPushButton*>("load");
   if(source->currentIndex() == 0)
   {
      source->setCurrentIndex(1);
      token->setText("fixture");
      window->findChild<QLineEdit*>("organization")->setText("contoso");
      window->findChild<QLineEdit*>("target")->setText("/tmp/contoso");
      load->click();
   }
   else if(source->currentIndex() == 2)
   {
      if(load->isEnabled())
      {
         QApplication::exit(window->findChild<QPlainTextEdit*>("status")->toPlainText() == "Canceled." ? 0 : 1);
         return;
      }
      window->findChild<QPushButton*>("cancel")->click();
   }
   else if(load->isEnabled() && rows->count() == 2)
   {
      if(window->findChild<QPlainTextEdit*>("status")->toPlainText() == "Done")
      {
         reset = false;
         source->setCurrentIndex(2);
         if(!reset || !token->text().isEmpty() || rows->count() || sync->isEnabled())
         {
            QApplication::exit(1);
            return;
         }
         token->setText("previous");
         reset = false;
         window->findChild<QLineEdit*>("server")->setText("https://example.org");
         if(!reset || !token->text().isEmpty())
         {
            QApplication::exit(1);
            return;
         }
         window->findChild<QLineEdit*>("organization")->setText("contoso");
         token->setText("other");
         load->click();
         QTimer::singleShot(10, exercise);
         return;
      }
      rows->item(0)->setCheckState(Qt::Unchecked);
      if(!window->grab().save("quick-sync.png"))
      {
         QApplication::exit(1);
         return;
      }
      sync->click();
   }
   QTimer::singleShot(10, exercise);
}



/*******************************************************************************
 ** Schedule the journey once the production window enters its event loop.
 *******************************************************************************/
void schedule()
{
   QTimer::singleShot(0, exercise);
}
Q_COREAPP_STARTUP_FUNCTION(schedule)
}



/*******************************************************************************
 ** An incompatible host must fail before Qt starts.
 *******************************************************************************/
int main()
{
   const auto cancel = []
   {
      canceled = true;
      canceled.notify_all();
   };
   if(gclo_window_v1(2, fixture, cancel) != 2)
   {
      return (1);
   }
   return (gclo_window_v1(1, fixture, cancel));
}
